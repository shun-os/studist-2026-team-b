require "shellwords"
require "json"
require "open3"
require "tmpdir"

class VideoAudioTranscriber
  class TranscriptionError < StandardError; end

  def initialize(video_path:, language: "ja")
    @video_path = video_path
    @language = language
  end

  def call
    audio_path = extract_audio
    payload = transcribe_audio(audio_path)

    {
      text: payload[:text],
      segments: payload[:segments],
      warning: nil
    }
  rescue TranscriptionError => e
    Rails.logger.warn("[VideoAudioTranscriber] #{e.message}")
    {
      text: "",
      segments: [],
      warning: e.message
    }
  ensure
    File.delete(audio_path) if defined?(audio_path) && audio_path && File.exist?(audio_path)
  end

  def self.transcript_for_range(segments, start_time, end_time)
    Array(segments)
      .select { |segment| segment[:start] < end_time && segment[:end] > start_time }
      .map { |segment| segment[:text] }
      .join(" ")
      .squeeze(" ")
      .strip
  end

  private

  def extract_audio
    output = File.join(Dir.tmpdir, "studio-audio-#{Process.pid}-#{SecureRandom.hex(4)}.wav")
    cmd = [
      "ffmpeg", "-y",
      "-i", Shellwords.escape(@video_path),
      "-vn",
      "-ac", "1",
      "-ar", "16000",
      "-c:a", "pcm_s16le",
      Shellwords.escape(output)
    ].join(" ")

    success = system(cmd, out: File::NULL, err: File::NULL)
    raise TranscriptionError, "動画から音声を抽出できませんでした" unless success && File.exist?(output)

    if File.size(output) < 1_000
      raise TranscriptionError, "動画に音声トラックが見つかりませんでした"
    end

    output
  end

  def transcribe_audio(audio_path)
    if openai_enabled?
      transcribe_with_openai(audio_path)
    else
      transcribe_with_node_whisper(audio_path)
    end
  end

  def openai_enabled?
    ENV["OPENAI_API_KEY"].to_s.strip.present?
  end

  def transcribe_with_openai(audio_path)
    require "net/http"
    require "uri"

    boundary = "----RubyMultipart#{SecureRandom.hex(16)}"
    file_body = File.binread(audio_path)

    body = []
    body << "--#{boundary}\r\n"
    body << "Content-Disposition: form-data; name=\"file\"; filename=\"audio.wav\"\r\n"
    body << "Content-Type: audio/wav\r\n\r\n"
    body << file_body
    body << "\r\n"
    body << "--#{boundary}\r\n"
    body << "Content-Disposition: form-data; name=\"model\"\r\n\r\n"
    body << "whisper-1\r\n"
    body << "--#{boundary}\r\n"
    body << "Content-Disposition: form-data; name=\"language\"\r\n\r\n"
    body << "#{@language == 'en' ? 'en' : 'ja'}\r\n"
    body << "--#{boundary}\r\n"
    body << "Content-Disposition: form-data; name=\"response_format\"\r\n\r\n"
    body << "verbose_json\r\n"
    body << "--#{boundary}--\r\n"

    uri = URI("https://api.openai.com/v1/audio/transcriptions")
    request = Net::HTTP::Post.new(uri)
    request["Authorization"] = "Bearer #{ENV['OPENAI_API_KEY'].to_s.strip}"
    request["Content-Type"] = "multipart/form-data; boundary=#{boundary}"
    request.body = body.join

    http = Net::HTTP.new(uri.host, uri.port)
    http.use_ssl = true
    http.open_timeout = 15
    http.read_timeout = 300
    response = http.request(request)

    unless response.is_a?(Net::HTTPSuccess)
      raise TranscriptionError, "OpenAI Whisper API で文字起こしに失敗しました"
    end

    payload = JSON.parse(response.body)
    normalize_payload(
      text: payload["text"],
      segments: Array(payload["segments"]).map do |segment|
        {
          start: segment["start"].to_f,
          end: segment["end"].to_f,
          text: segment["text"].to_s.strip
        }
      end
    )
  rescue JSON::ParserError
    raise TranscriptionError, "OpenAI Whisper API の応答を解析できませんでした"
  end

  def transcribe_with_node_whisper(audio_path)
    script_path = Rails.root.join("scripts/transcribe-audio.mjs")
    raise TranscriptionError, "文字起こしスクリプトが見つかりません" unless File.exist?(script_path)

    stdout, stderr, status = Open3.capture3("node", script_path.to_s, audio_path, whisper_language)
    unless status.success?
      message = stderr.to_s.strip.presence || "ローカル Whisper で文字起こしに失敗しました"
      raise TranscriptionError, message
    end

    payload = JSON.parse(stdout)
    normalize_payload(
      text: payload["text"],
      segments: Array(payload["segments"]).map do |segment|
        {
          start: segment["start"].to_f,
          end: segment["end"].to_f,
          text: segment["text"].to_s.strip
        }
      end
    )
  rescue JSON::ParserError
    raise TranscriptionError, "文字起こし結果の解析に失敗しました"
  end

  def normalize_payload(text:, segments:)
    cleaned_segments = segments
      .select { |segment| segment[:text].present? }
      .sort_by { |segment| segment[:start] }

    {
      text: text.to_s.strip.presence || cleaned_segments.map { |segment| segment[:text] }.join(" ").strip,
      segments: cleaned_segments
    }
  end

  def whisper_language
    case @language.to_s.downcase
    when "en", "english" then "english"
    else "japanese"
    end
  end
end
