class ImageAnnotationPostprocessor
  MAX_ANNOTATIONS = 4
  MAX_BOX_AREA = 0.45
  MIN_BOX_AREA = 0.0015
  MAX_BOX_SIDE = 0.85
  SNAP_IOU = 0.3
  ARROW_SNAP = 0.12
  STYLES = %w[box spotlight arrow circle].freeze

  def initialize(annotations:, visible_objects: [], image_width: nil, image_height: nil)
    @annotations = Array(annotations)
    @image_width = image_width.to_i.positive? ? image_width.to_f : nil
    @image_height = image_height.to_i.positive? ? image_height.to_f : nil
    @visible_objects = Array(visible_objects).filter_map { |item| normalize_box(item) }
  end

  def call
    items = @annotations.filter_map { |item| normalize_annotation(item) }
    items = snap_to_visible_objects(items)
    items = keep_grounded(items)
    items = dedupe(items)
    items.first(MAX_ANNOTATIONS)
  end

  private

  def normalize_annotation(item)
    type = item["type"].to_s
    return nil unless %w[highlight rectangle circle arrow text number].include?(type)

    case type
    when "highlight", "rectangle"
      box = normalize_box(item)
      return nil unless box

      box["type"] = type
      box["label"] = shorten(item["label"]) if item["label"].present?
      box["color"] = item["color"] if item["color"].present?
      style = item["style"].to_s
      box["style"] = style if STYLES.include?(style)
      box["style"] ||= "spotlight" if type == "highlight"
      box
    when "circle"
      scale = detect_scale(item.values_at("x", "y", "cx", "cy", "r"))
      x = scaled(item["x"] || item["cx"], :x, scale)
      y = scaled(item["y"] || item["cy"], :y, scale)
      r = scaled_size(item["r"] || 0.08, :x, scale)
      return nil unless x && y && r

      {
        "type" => "circle",
        "x" => clamp(x),
        "y" => clamp(y),
        "r" => clamp(r, 0.03, 0.18),
        "color" => item["color"]
      }.compact
    when "arrow"
      scale = detect_scale((item["from"].to_a + item["to"].to_a))
      from = point(item["from"], scale)
      to = point(item["to"], scale)
      return nil unless from && to
      return nil if distance(from, to) < 0.04

      { "type" => "arrow", "from" => from, "to" => to, "color" => item["color"] }.compact
    when "text"
      text = shorten(item["text"])
      return nil if text.blank?

      scale = detect_scale(item.values_at("x", "y"))
      {
        "type" => "text",
        "x" => clamp(scaled(item["x"], :x, scale) || 0.04, 0.02, 0.92),
        "y" => clamp(scaled(item["y"], :y, scale) || 0.04, 0.02, 0.92),
        "text" => text,
        "color" => item["color"]
      }.compact
    when "number"
      # No coordinates: the renderer anchors the badge to the first target box.
      {
        "type" => "number",
        "text" => item["text"].presence || "1",
        "color" => item["color"].presence || "#EF4444"
      }
    end
  end

  def normalize_box(item)
    box =
      if item["gx1"] && item["gy1"] && item["gx2"] && item["gy2"]
        box_from_grid(item, :grid)
      else
        values = item.values_at("x1", "y1", "x2", "y2", "left", "top", "right", "bottom", "x", "y", "width", "height")
        scale = detect_scale(values)
        box_from_corners(item, scale) || box_from_top_left(item, scale)
      end
    return nil unless box

    x, y, width, height = box.values_at(:x, :y, :width, :height)
    x = clamp(x)
    y = clamp(y)
    width = clamp(width, 0.025, [MAX_BOX_SIDE, 1.0 - x].min)
    height = clamp(height, 0.025, [MAX_BOX_SIDE, 1.0 - y].min)
    return nil if width > MAX_BOX_SIDE || height > MAX_BOX_SIDE

    area = width * height
    return nil if area > MAX_BOX_AREA || area < MIN_BOX_AREA

    result = {
      "x" => x.round(4),
      "y" => y.round(4),
      "width" => width.round(4),
      "height" => height.round(4)
    }
    result["name"] = item["name"].to_s if item["name"].present?
    result["confidence"] = to_f(item["confidence"]) if item["confidence"]
    result
  end

  def box_from_grid(item, scale)
    x1 = scaled(item["gx1"], :x, scale)
    y1 = scaled(item["gy1"], :y, scale)
    x2 = scaled(item["gx2"], :x, scale)
    y2 = scaled(item["gy2"], :y, scale)
    corners_to_box(x1, y1, x2, y2)
  end

  def box_from_corners(item, scale)
    x1 = scaled(item["x1"] || item["left"], :x, scale)
    y1 = scaled(item["y1"] || item["top"], :y, scale)
    x2 = scaled(item["x2"] || item["right"], :x, scale)
    y2 = scaled(item["y2"] || item["bottom"], :y, scale)
    corners_to_box(x1, y1, x2, y2)
  end

  def box_from_top_left(item, scale)
    return nil if item["cx"] || item["cy"]

    width = scaled_size(item["width"], :x, scale)
    height = scaled_size(item["height"], :y, scale)
    x = scaled(item["x"], :x, scale)
    y = scaled(item["y"], :y, scale)
    return nil unless x && y && width && height && width > 0 && height > 0

    { x: x, y: y, width: width, height: height }
  end

  def corners_to_box(x1, y1, x2, y2)
    return nil unless x1 && y1 && x2 && y2

    left = [x1, x2].min
    top = [y1, y2].min
    width = (x1 - x2).abs
    height = (y1 - y2).abs
    return nil if width <= 0 || height <= 0

    { x: left, y: top, width: width, height: height }
  end

  def snap_to_visible_objects(items)
    return items if @visible_objects.empty?

    items.map do |item|
      case item["type"]
      when "rectangle", "highlight"
        target = best_overlapping_object(item)
        next item unless target

        item.merge(
          "x" => target["x"],
          "y" => target["y"],
          "width" => target["width"],
          "height" => target["height"]
        )
      when "arrow"
        target = nearest_object(item["to"])
        next item unless target && distance(item["to"], center_of(target)) <= ARROW_SNAP

        item.merge("to" => center_of(target))
      else
        item
      end
    end
  end

  def keep_grounded(items)
    return items if @visible_objects.empty?

    items.select do |item|
      case item["type"]
      when "rectangle", "highlight"
        best_overlapping_object(item)
      when "arrow"
        @visible_objects.any? { |object| distance(item["to"], center_of(object)) <= ARROW_SNAP + 0.04 }
      else
        true
      end
    end
  end

  DEDUPE_IOU = 0.35

  def dedupe(items)
    seen = []
    kept_boxes = []
    kept_labels = []
    items.select do |item|
      if %w[rectangle highlight].include?(item["type"])
        # Two boxes over the same object (or the same label twice) confuse the
        # reader; keep only the first.
        next false if kept_boxes.any? { |box| iou(item, box) > DEDUPE_IOU }
        next false if item["label"].present? && kept_labels.include?(item["label"])

        kept_boxes << item
        kept_labels << item["label"] if item["label"].present?
        next true
      end

      key =
        case item["type"]
        when "text", "number"
          [item["type"], item["text"]]
        when "arrow"
          ["arrow", (item["to"][0] * 10).round, (item["to"][1] * 10).round]
        else
          item["type"]
        end
      next false if seen.include?(key)

      seen << key
      true
    end
  end

  def best_overlapping_object(box)
    scored = @visible_objects.map { |object| [object, iou(box, object)] }
    object, score = scored.max_by { |(_, value)| value }
    return nil unless object && score >= SNAP_IOU

    object
  end

  def nearest_object(point)
    return nil unless point

    @visible_objects.min_by { |object| distance(point, center_of(object)) }
  end

  def iou(a, b)
    x1 = [a["x"].to_f, b["x"].to_f].max
    y1 = [a["y"].to_f, b["y"].to_f].max
    x2 = [a["x"].to_f + a["width"].to_f, b["x"].to_f + b["width"].to_f].min
    y2 = [a["y"].to_f + a["height"].to_f, b["y"].to_f + b["height"].to_f].min
    intersection = [0.0, x2 - x1].max * [0.0, y2 - y1].max
    union = (a["width"].to_f * a["height"].to_f) + (b["width"].to_f * b["height"].to_f) - intersection
    return 0.0 if union <= 0

    intersection / union
  end

  def center_of(box)
    [
      box["x"].to_f + (box["width"].to_f / 2.0),
      box["y"].to_f + (box["height"].to_f / 2.0)
    ]
  end

  def point(value, scale)
    return nil unless value.is_a?(Array) && value.size >= 2

    x = scaled(value[0], :x, scale)
    y = scaled(value[1], :y, scale)
    return nil unless x && y

    [clamp(x), clamp(y)]
  end

  def detect_scale(values)
    nums = Array(values).map { |value| to_f(value) }.compact
    return :unit if nums.empty?

    max = nums.max
    return :unit if max <= 1.05
    return :grid if max <= 10.5

    :pixel
  end

  def scaled(value, axis, scale)
    number = to_f(value)
    return nil unless number

    case scale
    when :grid
      number / 10.0
    when :pixel
      dim = axis == :y ? @image_height : @image_width
      return nil unless dim

      number / dim
    else
      number
    end
  end

  def scaled_size(value, axis, scale)
    number = scaled(value, axis, scale)
    return nil unless number

    number.abs
  end

  def distance(a, b)
    return 1.0 unless a && b

    Math.sqrt(((a[0] - b[0])**2) + ((a[1] - b[1])**2))
  end

  def shorten(value)
    text = value.to_s.gsub(/\s+/, " ").strip
    return nil if text.blank?

    text.length > 14 ? text[0, 14] : text
  end

  def clamp(value, min = 0.0, max = 1.0)
    number = to_f(value)
    return min unless number

    [[number, min].max, max].min
  end

  def to_f(value)
    return nil if value.nil?

    Float(value)
  rescue ArgumentError, TypeError
    nil
  end
end
