module Api
  module V1
    class StudioController < ApplicationController
      # POST /api/v1/studio/analyze
      def analyze
        video = params[:video]
        unless video.respond_to?(:read)
          render json: { error: "動画ファイルが必要です" }, status: :bad_request
          return
        end

        ext = File.extname(video.original_filename.presence || ".mp4")
        tmp = Tempfile.new(["studio-video", ext])
        tmp.binmode
        source = video.respond_to?(:tempfile) ? video.tempfile : video
        source.rewind if source.respond_to?(:rewind)
        IO.copy_stream(source, tmp)
        tmp.flush

        result = VideoStepGenerator.new(
          video_path: tmp.path,
          prompt: params[:prompt],
          language: params[:language],
          split_method: params[:split_method]
        ).call

        render json: result
      rescue StandardError => e
        Rails.logger.error("[Studio#analyze] #{e.class}: #{e.message}")
        render json: { error: sanitize_error(e.message) }, status: :unprocessable_entity
      ensure
        tmp&.close
        tmp&.unlink
      end

      private

      def sanitize_error(message)
        message.to_s
                .gsub(/sk-ant-[a-zA-Z0-9_-]+/, "[REDACTED]")
                .gsub(ENV["ANTHROPIC_API_KEY"].to_s, "[REDACTED]")
      end
    end
  end
end
