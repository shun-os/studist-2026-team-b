require "shellwords"
require "base64"
require "tmpdir"

class VideoStepGenerator
  SCENE_THRESHOLD = 0.32
  MIN_STEP_DURATION = 3.0
  MAX_STEPS = 10
  MIN_STEPS = 2

  def initialize(video_path:, prompt: nil, language: nil, split_method: nil)
    @video_path = video_path
    @prompt = prompt.to_s.strip.presence
    @language = language.to_s.strip.presence || "ja"
    @split_method = split_method.to_s.strip == "equal" ? "equal" : "action"
  end

  def call
    duration = probe_duration
    transcription = VideoAudioTranscriber.new(
      video_path: @video_path,
      language: @language
    ).call
    transcript_segments = transcription[:segments]

    cut_times = detect_cut_times(duration)
    segments = build_segments(cut_times, duration)
    steps = segments.each_with_index.map { |segment, index| build_step(segment, index + 1, segments.size) }
    ai_enhanced = enrich_with_claude!(steps, duration, transcript_segments, transcription[:warning])

    {
      title: ai_enhanced[:title],
      description: ai_enhanced[:description],
      duration: duration.round(2),
      ai_enhanced: ai_enhanced[:ai_enhanced],
      ai_warning: combine_warnings(transcription[:warning], ai_enhanced[:ai_warning]),
      transcript_available: transcript_segments.any?,
      steps: apply_ai_copy(steps, ai_enhanced[:steps], transcript_segments)
    }
  end

  private

  def probe_duration
    output = `#{ffprobe_cmd} 2>&1`
    raise "動画の長さを取得できませんでした" unless $?.success?

    duration = output.to_f
    raise "動画の長さが不正です" if duration <= 0

    duration
  end

  def ffprobe_cmd
    "ffprobe -v error -show_entries format=duration -of default=noprint_wrappers=1:nokey=1 #{Shellwords.escape(@video_path)}"
  end

  def detect_cut_times(duration)
    return evenly_divided_cut_times(duration) if @split_method == "equal"

    output = `ffmpeg -i #{Shellwords.escape(@video_path)} -filter:v "select='gt(scene,#{SCENE_THRESHOLD})',showinfo" -vsync vfr -f null - 2>&1`
    scene_times = output.scan(/pts_time:([\d.]+)/).flatten.map(&:to_f).uniq.sort

    cut_times = [0.0]
    scene_times.each do |time|
      next if time <= 0 || time >= duration
      next if cut_times.last && (time - cut_times.last) < MIN_STEP_DURATION

      cut_times << time
    end

    return evenly_divided_cut_times(duration) if cut_times.size < MIN_STEPS
    return evenly_divided_cut_times(duration, MAX_STEPS) if cut_times.size > MAX_STEPS

    cut_times
  end

  def evenly_divided_cut_times(duration, step_count = nil)
    step_count ||= [[(duration / 8.0).ceil, MIN_STEPS].max, MAX_STEPS].min
    interval = duration / step_count
    (0...step_count).map { |index| index * interval }
  end

  def build_segments(cut_times, duration)
    segments = []
    cut_times.each_with_index do |start_time, index|
      end_time = cut_times[index + 1] || duration
      next if end_time - start_time < 0.5

      segments << {
        start_time: start_time,
        end_time: end_time,
        midpoint: start_time + ((end_time - start_time) / 2.0)
      }
    end
    segments
  end

  def build_step(segment, index, total)
    thumbnail_path = extract_thumbnail(segment[:midpoint])
    thumbnail_base64 = Base64.strict_encode64(File.binread(thumbnail_path))

    {
      title: step_title(index, total),
      description: step_description(index, total, segment),
      position: index,
      start_time: segment[:start_time].round(2),
      end_time: segment[:end_time].round(2),
      thumbnail_base64: "data:image/jpeg;base64,#{thumbnail_base64}",
      image_base64: thumbnail_base64
    }
  ensure
    File.delete(thumbnail_path) if thumbnail_path && File.exist?(thumbnail_path)
  end

  def enrich_with_claude!(steps, duration, transcript_segments, transcription_warning)
    return fallback_copy(steps, duration, transcript_segments, ai_enhanced: false, ai_warning: transcription_warning) unless ClaudeVideoAnalyzer.enabled?

    step_frames = steps.map do |step|
      {
        position: step[:position],
        start_time: step[:start_time],
        end_time: step[:end_time],
        image_base64: step[:image_base64],
        transcript: VideoAudioTranscriber.transcript_for_range(
          transcript_segments,
          step[:start_time],
          step[:end_time]
        )
      }
    end

    analysis = ClaudeVideoAnalyzer.new(
      step_frames: step_frames,
      duration: duration,
      user_prompt: @prompt,
      full_transcript: transcript_segments.map { |segment| segment[:text] }.join(" ").strip.presence
    ).call

    {
      title: analysis[:title].presence || title_suggestion,
      description: analysis[:description].presence || description_suggestion(duration, steps.size),
      steps: analysis[:steps],
      ai_enhanced: true,
      ai_warning: transcription_warning
    }
  rescue ClaudeVideoAnalyzer::ApiError, ClaudeVideoAnalyzer::ConfigurationError => e
    Rails.logger.warn("[VideoStepGenerator] Claude analysis skipped: #{e.message}")
    fallback_copy(
      steps,
      duration,
      transcript_segments,
      ai_enhanced: false,
      ai_warning: combine_warnings(transcription_warning, "AI解析に失敗したため、テンプレート文言を使用しています（#{e.message}）")
    )
  end

  def fallback_copy(steps, duration, transcript_segments, ai_enhanced:, ai_warning: nil)
    {
      title: title_suggestion,
      description: description_suggestion(duration, steps.size),
      steps: steps.map do |step|
        transcript = VideoAudioTranscriber.transcript_for_range(
          transcript_segments,
          step[:start_time],
          step[:end_time]
        )

        {
          position: step[:position],
          title: step[:title],
          description: transcript.presence || step[:description]
        }
      end,
      ai_enhanced: ai_enhanced,
      ai_warning: ai_warning
    }
  end

  def apply_ai_copy(steps, ai_steps, transcript_segments)
    ai_steps_by_position = ai_steps.index_by { |step| step[:position] }

    steps.each_with_index.map do |step, index|
      ai_step = ai_steps_by_position[step[:position]] || ai_steps[index]
      transcript = VideoAudioTranscriber.transcript_for_range(
        transcript_segments,
        step[:start_time],
        step[:end_time]
      )

      step.merge(
        title: ai_step&.dig(:title).presence || step[:title],
        description: ai_step&.dig(:description).presence || transcript.presence || step[:description]
      ).except(:image_base64)
    end
  end

  def combine_warnings(*warnings)
    warnings.compact.map(&:strip).reject(&:empty?).uniq.join(" ")
  end

  def extract_thumbnail(time)
    output = File.join(Dir.tmpdir, "studio-thumb-#{Process.pid}-#{SecureRandom.hex(4)}.jpg")
    cmd = [
      "ffmpeg", "-y",
      "-ss", format("%.3f", time),
      "-i", Shellwords.escape(@video_path),
      "-frames:v", "1",
      "-q:v", "2",
      Shellwords.escape(output)
    ].join(" ")

    system(cmd, out: File::NULL, err: File::NULL)
    raise "サムネイルの生成に失敗しました" unless File.exist?(output)

    output
  end

  def title_suggestion
    return @prompt if @prompt.present?

    "動画から作成したマニュアル"
  end

  def description_suggestion(duration, step_count)
    base = "アップロードした動画（約#{duration.round}秒）を解析し、#{step_count}つのステップに自動分割しました。"
    return base unless @prompt.present?

    "#{base}\n作成テーマ: #{@prompt}"
  end

  def step_title(index, total)
    return "#{@prompt}（#{index}/#{total}）" if @prompt.present?

    case index
    when 1 then "準備・確認"
    when total then "仕上げ・完了"
    else "作業 #{index}"
    end
  end

  def step_description(index, total, segment)
    duration = (segment[:end_time] - segment[:start_time]).round(1)
  <<~TEXT.strip
    動画の #{format_time(segment[:start_time])} 〜 #{format_time(segment[:end_time])}（約#{duration}秒）の区間をステップ #{index}/#{total} として自動分割しました。
    内容を確認し、必要に応じて説明文を編集してください。
  TEXT
  end

  def format_time(seconds)
    minutes = (seconds / 60).floor
    remain = (seconds % 60).floor
    format("%d:%02d", minutes, remain)
  end
end
