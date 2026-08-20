module Api
  module V1
    class StudioController < ApplicationController
      wrap_parameters false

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

      # POST /api/v1/studio/annotate_image
      def annotate_image
        unless ClaudeImageAnnotator.enabled?
          render json: { error: "ANTHROPIC_API_KEY が設定されていません" }, status: :unprocessable_entity
          return
        end

        image = build_single_image_payload
        unless image
          render json: { error: "画像ファイルが必要です" }, status: :bad_request
          return
        end

        result = ImageAnnotator.new(
          images: [image],
          instruction: params[:instruction] || params.dig(:studio, :instruction)
        ).call.first

        render json: result
      rescue ImageAnnotator::Error => e
        Rails.logger.error("[Studio#annotate_image] #{e.message}")
        render json: { error: sanitize_error(e.message) }, status: :unprocessable_entity
      end

      # POST /api/v1/studio/annotate_images
      def annotate_images
        unless ClaudeImageAnnotator.enabled?
          render json: { error: "ANTHROPIC_API_KEY が設定されていません" }, status: :unprocessable_entity
          return
        end

        images = build_batch_image_payloads
        if images.empty?
          render json: { error: "画像が必要です" }, status: :bad_request
          return
        end

        results = ImageAnnotator.new(
          images: images.first(8),
          instruction: params[:instruction] || params.dig(:studio, :instruction)
        ).call

        render json: { images: results }
      rescue ImageAnnotator::Error => e
        Rails.logger.error("[Studio#annotate_images] #{e.message}")
        render json: { error: sanitize_error(e.message) }, status: :unprocessable_entity
      end

      private

      def sanitize_error(message)
        message.to_s
                .gsub(/sk-ant-[a-zA-Z0-9_-]+/, "[REDACTED]")
                .gsub(ENV["ANTHROPIC_API_KEY"].to_s, "[REDACTED]")
      end

      def request_param(*keys)
        keys.each do |key|
          value = params[key]
          return value if value.present?
          nested = params.dig(:studio, key)
          return nested if nested.present?
        end
        nil
      end

      def build_single_image_payload
        file = params[:image]
        if file.respond_to?(:read)
          return {
            position: 1,
            step_number: request_param(:step_number),
            title: request_param(:title),
            description: request_param(:description),
            file: file
          }
        end

        base64 = request_param(:image_base64).to_s
        return nil if base64.blank?

        {
          position: 1,
          step_number: request_param(:step_number),
          title: request_param(:title),
          description: request_param(:description),
          image_base64: base64,
          media_type: request_param(:media_type)
        }
      end

      def build_batch_image_payloads
        items = request_param(:items)
        items = JSON.parse(items) if items.is_a?(String)
        Array(items).each_with_index.filter_map do |item, index|
          data = item.respond_to?(:to_unsafe_h) ? item.to_unsafe_h : item
          data = data.with_indifferent_access
          next if data[:image_base64].blank? && data[:image].blank?

          {
            position: (data[:position].presence || index + 1).to_i,
            step_number: data[:step_number],
            title: data[:title],
            description: data[:description],
            image_base64: data[:image_base64],
            media_type: data[:media_type]
          }
        end
      rescue JSON::ParserError
        []
      end
    end
  end
end
