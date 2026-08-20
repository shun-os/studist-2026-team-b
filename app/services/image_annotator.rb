require "base64"
require "open3"
require "tmpdir"
require "thread"

# Pipeline: detect (grid-based vision pass) -> verify (self-inspection of the
# drawn box) -> candidate selection (Set-of-Mark style: the model only chooses
# between mechanically generated boxes, never emits coordinates for fixes)
# -> render (all decorations derived deterministically from the final box).
class ImageAnnotator
  class Error < StandardError; end

  MAX_PARALLEL = 3

  def initialize(images:, instruction: nil)
    @images = Array(images)
    @instruction = instruction
  end

  def call
    raise Error, "画像がありません" if @images.empty?
    raise Error, "ANTHROPIC_API_KEY が設定されていません" unless ClaudeImageAnnotator.enabled?

    annotate_all
  rescue ClaudeImageAnnotator::ConfigurationError, ClaudeImageAnnotator::ApiError, ImageAnnotationRenderer::RenderError, ArgumentError => e
    raise Error, e.message
  end

  private

  def annotate_all
    return [annotate_one(@images.first, 0)] if @images.size == 1

    results = Array.new(@images.size)
    error = nil
    mutex = Mutex.new
    queue = Queue.new
    @images.each_with_index { |image, index| queue << [image, index] }

    workers = [MAX_PARALLEL, @images.size].min.times.map do
      Thread.new do
        loop do
          image, index = queue.pop(true)
          results[index] = annotate_one(image, index)
        rescue ThreadError
          break
        rescue StandardError => e
          mutex.synchronize { error ||= e }
        end
      end
    end
    workers.each(&:join)
    raise error if error

    results
  end

  def annotate_one(image, index)
    position = image[:position].presence || (index + 1)
    decoded = decode_image(image)
    ext = decoded[:media_type] == "image/png" ? ".png" : ".jpg"

    Dir.mktmpdir("annotate-src-") do |dir|
      input_path = File.join(dir, "source#{ext}")
      oriented_path = File.join(dir, "oriented.jpg")
      File.binwrite(input_path, Base64.decode64(decoded[:base64]))
      size = ImageSize.prepare(input_path, oriented_path)
      gridded_path = File.join(dir, "gridded.jpg")
      ImageSize.overlay_grid(oriented_path, gridded_path)
      gridded_base64 = Base64.strict_encode64(File.binread(gridded_path))

      payload = {
        position: position,
        step_number: image[:step_number],
        title: image[:title],
        description: image[:description],
        media_type: "image/jpeg",
        image_base64: gridded_base64,
        width: size[:width],
        height: size[:height]
      }
      plan = ClaudeImageAnnotator.new(images: [payload], instruction: @instruction).call.first || {}
      annotations = ImageAnnotationPostprocessor.new(
        annotations: plan[:annotations],
        visible_objects: plan[:visible_objects],
        image_width: size[:width],
        image_height: size[:height]
      ).call
      log_boxes("detect", position, annotations)
      annotations = ground_rectangle_positions(
        oriented_path: oriented_path,
        annotations: annotations
      )
      log_boxes("grounded", position, annotations)
      annotations = dedupe_overlapping_boxes(annotations)
      bytes = ImageAnnotationRenderer.new(image_path: oriented_path, annotations: annotations).call

      {
        position: position,
        annotations: annotations,
        image_base64: "data:image/jpeg;base64,#{Base64.strict_encode64(bytes)}"
      }
    end
  end

  def log_boxes(stage, position, annotations)
    boxes = Array(annotations).filter_map do |item|
      next unless %w[rectangle highlight].include?(item["type"])

      "#{item['label']}(#{item['x']},#{item['y']},#{item['width']},#{item['height']})"
    end
    Rails.logger.info("[ImageAnnotator] pos=#{position} #{stage}: #{boxes.join(' / ')}")
  end

  # If two boxes end up over the same object keep the first.
  def dedupe_overlapping_boxes(annotations)
    kept = []
    annotations.select do |item|
      next true unless %w[rectangle highlight].include?(item["type"])

      duplicate = kept.any? { |box| box_iou(box, item) > 0.35 }
      kept << item unless duplicate
      !duplicate
    end
  end

  def box_iou(a, b)
    x1 = [a["x"].to_f, b["x"].to_f].max
    y1 = [a["y"].to_f, b["y"].to_f].max
    x2 = [a["x"].to_f + a["width"].to_f, b["x"].to_f + b["width"].to_f].min
    y2 = [a["y"].to_f + a["height"].to_f, b["y"].to_f + b["height"].to_f].min
    intersection = [0.0, x2 - x1].max * [0.0, y2 - y1].max
    union = (a["width"].to_f * a["height"].to_f) + (b["width"].to_f * b["height"].to_f) - intersection
    return 0.0 if union <= 0

    intersection / union
  end

  # Quality gate. Draw the detected box on the photo and let the vision model
  # inspect it. When it disapproves, it never emits coordinates (its coordinate
  # corrections proved unreliable); instead it picks the best of mechanically
  # shifted/scaled candidate boxes, and the pick is verified once more.
  def ground_rectangle_positions(oriented_path:, annotations:)
    annotations.filter_map do |annotation|
      next annotation unless %w[rectangle highlight].include?(annotation["type"])

      ground_one_rectangle(oriented_path, annotation)
    rescue StandardError => e
      Rails.logger.warn("[ImageAnnotator] annotation grounding skipped: #{e.message}")
      annotation
    end
  end

  GROUND_ROUNDS = 2
  MAX_GROWTH = 2.2

  def ground_one_rectangle(oriented_path, annotation)
    current = annotation
    max_area = [annotation["width"].to_f * annotation["height"].to_f * MAX_GROWTH, 0.5].min
    GROUND_ROUNDS.times do |round|
      result = verify_one_rectangle(oriented_path, current)
      log_verify(annotation, "round#{round}", result)
      return current if result.nil? || result[:ok]
      return nil if result[:missing]

      chosen = choose_best_candidate(oriented_path, current, result, max_area: max_area)
      if chosen.nil? || same_box?(chosen, current)
        # No better placement found. Keep a loose-but-correct box, drop a box
        # that the checker says contains the wrong object.
        return result[:match] == false ? nil : current
      end

      current = chosen
    end

    final = verify_one_rectangle(oriented_path, current)
    log_verify(annotation, "final", final)
    return current if final.nil? || final[:ok]
    return nil if final[:missing] || final[:match] == false
    return current if same_box?(current, annotation)

    # Still imperfect after the correction budget: let the model pick between
    # the original detection and the corrected box instead of trusting the last
    # step blindly.
    pick_between(oriented_path, annotation, [annotation, current]) || current
  end

  def pick_between(oriented_path, annotation, boxes)
    Dir.mktmpdir("annotate-pick-") do |dir|
      images = boxes.each_with_index.filter_map do |box, index|
        letter = CANDIDATE_LETTERS[index]
        overlay_path = File.join(dir, "pick-#{letter}.jpg")
        next unless render_box_overlay(oriented_path, overlay_path, box, max_edge: 900)

        {
          position: index + 1,
          media_type: "image/jpeg",
          image_base64: Base64.strict_encode64(File.binread(overlay_path)),
          context_text: "候補 #{CANDIDATE_LETTERS[index]}"
        }
      end
      return nil if images.size < 2

      letter = ClaudeImageAnnotator.new(
        images: images,
        instruction: annotation["label"].presence || annotation["name"],
        mode: :choose
      ).call
      Rails.logger.info("[ImageAnnotator] pick_between #{annotation['label']} -> #{letter.inspect}")
      index = letter && CANDIDATE_LETTERS.index(letter)
      index && index < boxes.size ? boxes[index] : nil
    end
  end

  def log_verify(annotation, stage, result)
    Rails.logger.info(
      "[ImageAnnotator] verify #{annotation['label']} #{stage} " \
      "ok=#{result && result[:ok]} match=#{result && result[:match]} content=#{result && result[:content]}"
    )
  end

  def same_box?(a, b)
    %w[x y width height].all? { |key| (a[key].to_f - b[key].to_f).abs < 0.005 }
  end

  def verify_one_rectangle(oriented_path, annotation)
    Dir.mktmpdir("annotate-verify-") do |dir|
      overlay_path = File.join(dir, "overlay.jpg")
      next nil unless render_box_overlay(oriented_path, overlay_path, annotation)

      ClaudeImageAnnotator.new(
        images: [{
          position: 1,
          media_type: "image/jpeg",
          image_base64: Base64.strict_encode64(File.binread(overlay_path))
        }],
        instruction: annotation["label"].presence || annotation["name"],
        mode: :verify
      ).call
    end
  end

  CANDIDATE_LETTERS = ("A".."Z").to_a

  def choose_best_candidate(oriented_path, annotation, verify_result, max_area: nil)
    candidates = candidate_boxes(annotation, Array(verify_result[:problems]), max_area: max_area)
    return nil if candidates.size < 2

    Dir.mktmpdir("annotate-choose-") do |dir|
      images = candidates.each_with_index.filter_map do |candidate, index|
        letter = CANDIDATE_LETTERS[index]
        overlay_path = File.join(dir, "candidate-#{letter}.jpg")
        next unless render_box_overlay(oriented_path, overlay_path, candidate, max_edge: 900)

        {
          position: index + 1,
          media_type: "image/jpeg",
          image_base64: Base64.strict_encode64(File.binread(overlay_path)),
          context_text: "候補 #{letter}"
        }
      end
      return nil if images.size < 2

      target = annotation["label"].presence || annotation["name"]
      note = [verify_result[:content], Array(verify_result[:problems]).join(", ").presence].compact.join(" / ")
      letter = ClaudeImageAnnotator.new(
        images: images,
        instruction: [target, note.presence].compact.join("\n"),
        mode: :choose
      ).call
      Rails.logger.info("[ImageAnnotator] choose #{annotation['label']} -> #{letter.inspect}")
      return nil unless letter

      index = CANDIDATE_LETTERS.index(letter)
      return nil unless index && index < candidates.size

      candidates[index]
    end
  end

  # Mechanical local search moves around the detected box, driven by the
  # checker's diagnosis. The vision model only ever selects one of these, so a
  # bad pick can shift a box by at most one step - it cannot invent a wild
  # position. Each move is [dx, dy, scale_w, scale_h, anchor]:
  # dx/dy shift in box-size units, anchor controls which edge stays fixed when
  # the box grows.
  def candidate_boxes(annotation, problems, max_area: nil)
    x = annotation["x"].to_f
    y = annotation["y"].to_f
    w = annotation["width"].to_f
    h = annotation["height"].to_f
    return [] if w <= 0 || h <= 0

    moves = [[0.0, 0.0, 1.0, 1.0, :center]]
    cuts = problems & %w[cut_top cut_bottom cut_left cut_right]

    if cuts.any?
      if cuts.include?("cut_bottom")
        moves << [0.0, 0.0, 1.15, 1.45, :top]
        moves << [0.0, 0.45, 1.0, 1.0, :center]
      end
      if cuts.include?("cut_top")
        moves << [0.0, 0.0, 1.15, 1.45, :bottom]
        moves << [0.0, -0.45, 1.0, 1.0, :center]
      end
      if cuts.include?("cut_right")
        moves << [0.0, 0.0, 1.45, 1.15, :left]
        moves << [0.45, 0.0, 1.0, 1.0, :center]
      end
      if cuts.include?("cut_left")
        moves << [0.0, 0.0, 1.45, 1.15, :right]
        moves << [-0.45, 0.0, 1.0, 1.0, :center]
      end
      moves << [0.0, 0.0, 1.3, 1.3, :center] if cuts.size >= 2
    end
    if problems.include?("too_large")
      moves << [0.0, 0.0, 0.8, 0.8, :center]
      moves << [0.0, 0.0, 0.62, 0.62, :center]
    end
    if problems.include?("wrong_object") || (cuts.empty? && !problems.include?("too_large"))
      moves += [
        [0.75, 0.0, 1.0, 1.0, :center],
        [-0.75, 0.0, 1.0, 1.0, :center],
        [0.0, 0.75, 1.0, 1.0, :center],
        [0.0, -0.75, 1.0, 1.0, :center],
        [1.5, 0.0, 1.0, 1.0, :center],
        [-1.5, 0.0, 1.0, 1.0, :center],
        [0.0, 0.0, 1.3, 1.3, :center]
      ]
    end

    # Keep the correction budget bounded: no candidate may balloon past the
    # allowed growth of the original detection.
    if max_area
      moves = moves.select { |_, _, sw, sh, _| (w * sw) * (h * sh) <= max_area || (sw == 1.0 && sh == 1.0) }
    end

    boxes = moves.map do |dx, dy, sw, sh, anchor|
      new_w = (w * sw).clamp(0.02, 1.0)
      new_h = (h * sh).clamp(0.02, 1.0)
      new_x = x + (w * dx)
      new_y = y + (h * dy)
      new_x -= (new_w - w) / 2.0 unless %i[left right].include?(anchor)
      new_x -= (new_w - w) if anchor == :right
      new_y -= (new_h - h) / 2.0 unless %i[top bottom].include?(anchor)
      new_y -= (new_h - h) if anchor == :bottom
      new_x = new_x.clamp(0.0, 1.0 - new_w)
      new_y = new_y.clamp(0.0, 1.0 - new_h)
      annotation.merge(
        "x" => new_x.round(4),
        "y" => new_y.round(4),
        "width" => new_w.round(4),
        "height" => new_h.round(4)
      )
    end

    boxes.uniq { |box| box.values_at("x", "y", "width", "height").map { |v| (v * 200).round } }
  end

  def render_box_overlay(oriented_path, overlay_path, annotation, max_edge: nil)
    script = Rails.root.join("scripts/draw-box.mjs").to_s
    args = [
      "node", script, oriented_path, overlay_path,
      annotation["x"].to_s, annotation["y"].to_s,
      annotation["width"].to_s, annotation["height"].to_s
    ]
    args << max_edge.to_s if max_edge
    _stdout, _stderr, status = Open3.capture3(*args)
    status.success? && File.exist?(overlay_path)
  end

  def decode_image(image)
    if image[:image_base64].present?
      raw = image[:image_base64].to_s
      media_type = image[:media_type].presence || "image/jpeg"
      if raw.start_with?("data:")
        header, data = raw.split(",", 2)
        media_type = header[/:([^;]+)/, 1] || media_type
        raw = data.to_s
      end
      return { base64: raw, media_type: media_type }
    end

    file = image[:file]
    raise Error, "画像データがありません" unless file.respond_to?(:read)

    file.rewind if file.respond_to?(:rewind)
    bytes = file.read
    media_type = file.content_type.presence || "image/jpeg"
    { base64: Base64.strict_encode64(bytes), media_type: media_type }
  end
end
