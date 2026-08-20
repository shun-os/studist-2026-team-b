require "base64"

module Api
  module V1
    class ManualsController < ApplicationController
      include Rails.application.routes.url_helpers
      before_action :set_manual, only: [:show, :update, :destroy, :duplicate]

      ALLOWED_IMAGE_TYPES = %w[image/jpeg image/png image/webp].freeze
      MAX_IMAGE_BYTES = 5 * 1024 * 1024 # 5MB
      MAX_IMAGE_BASE64_BYTES = ((MAX_IMAGE_BYTES + 2) / 3) * 4

      # GET /api/v1/manuals
      def index
        @manuals = Manual.includes(:tags).with_attached_thumbnail.all
        render json: @manuals.map { |manual|
          {
            id: manual.id,
            title: manual.title,
            description: manual.description,
            tags: manual.tags,
            updated_at: manual.updated_at,
            step_count: manual.steps.count,
            thumbnail_url: manual.thumbnail.attached? ? url_for(manual.thumbnail) : nil
          }
        }
      end

      # POST /api/v1/manuals
      def create
        @manual = Manual.new(manual_params)
        
        if @manual.save
          attach_step_images_on_create

          render json: manual_json(@manual), status: :created
        else
          render json: { errors: @manual.errors.full_messages }, status: :unprocessable_entity
        end
      end

      # GET /api/v1/manuals/:id
      def show
        render json: manual_json(@manual)
      end

      # PATCH/PUT /api/v1/manuals/:id
      def update
        if @manual.update(manual_params)
          # ステップ画像の処理
          if params[:step_images].present?
            params[:step_images].each do |step_id, image|
              step = @manual.steps.find_by(id: step_id)
              if step
                if image == 'null' || image.nil?
                  # 画像を削除
                  step.image.purge if step.image.attached?
                else
                  # 新しい画像を添付
                  step.image.attach(image)
                end
              end
            end
          end
          
          render json: manual_json(@manual)
        else
          render json: { errors: @manual.errors.full_messages }, status: :unprocessable_entity
        end
      end

      # POST /api/v1/manuals/image_search
      #
      # ダミー実装（app/services/dummy_manual_search_assistant.rb）。
      # フロントエンドは画像選択直後に base64 化して保持し、全ターンで image_base64/
      # image_media_type を送る（1ターン目の画像を使い回す）。history はこれまでの
      # 往復（1ターン目の応答以降）、message は今回ユーザーが入力したテキスト
      # （1ターン目では画像に添える補足テキスト、2ターン目以降は絞り込みへの回答）。
      def image_search
        return if render_image_validation_error

        history = params[:history].present? ? JSON.parse(params[:history], symbolize_names: true) : []
        manuals = manuals_for_dummy_search

        result = DummyManualSearchAssistant.new.call(
          image_base64: params[:image_base64],
          image_media_type: params[:image_media_type],
          first_message: params[:first_message].to_s,
          history: history,
          current_message: params[:message].presence,
          manuals: manuals
        )

        render json: {
          status: result.status,
          confidence: result.confidence,
          keywords: result.keywords,
          candidates: result.candidates,
          question: result.question,
          message: result.message
        }
      rescue KeyError
        render json: { error: "ANTHROPIC_API_KEY が設定されていません" }, status: :internal_server_error
      rescue JSON::ParserError
        render json: { error: "historyの形式が不正です" }, status: :unprocessable_entity
      rescue StandardError => e
        render json: { error: "画像をうまく処理できませんでした", detail: e.message }, status: :bad_gateway
      end

      # POST /api/v1/manuals/chat_search
      #
      # ダミー実装（app/services/dummy_manual_chat_search_assistant.rb）。
      # 本番のベクトル検索（docs/teachme_biz_chatbot_vector_search_plan.md）の代わりに、
      # 既存マニュアル一覧をClaudeに渡してLLM-as-Judgeで判定する。
      def chat_search
        return render json: { error: "質問を入力してください" }, status: :unprocessable_entity if params[:query].blank?

        manuals = manuals_for_dummy_search

        result = DummyManualChatSearchAssistant.new.call(query: params[:query], manuals: manuals)

        render json: {
          status: result.status,
          manual_id: result.manual_id,
          reason: result.reason,
          message: result.message
        }
      rescue KeyError
        render json: { error: "ANTHROPIC_API_KEY が設定されていません" }, status: :internal_server_error
      rescue StandardError => e
        render json: { error: "検索をうまく処理できませんでした", detail: e.message }, status: :bad_gateway
      end

      # POST /api/v1/manuals/image_annotate
      #
      # ダミー実装（app/services/dummy_image_annotation_assistant.rb）。
      # 実際の画像描画（docs/ Image-Editing.md のSharp相当）はフロントエンドで
      # SVGオーバーレイとして行う。
      def image_annotate
        return if render_image_validation_error

        result = DummyImageAnnotationAssistant.new.call(
          image_base64: params[:image_base64],
          image_media_type: params[:image_media_type],
          step_description: params[:step_description].to_s
        )

        render json: {
          annotations: result.annotations.map { |a| a.to_h.compact },
          reason: result.reason
        }
      rescue KeyError
        render json: { error: "ANTHROPIC_API_KEY が設定されていません" }, status: :internal_server_error
      rescue StandardError => e
        render json: { error: "画像をうまく処理できませんでした", detail: e.message }, status: :bad_gateway
      end

      # DELETE /api/v1/manuals/:id
      def destroy
        @manual.destroy!
        head :no_content
      end

      # POST /api/v1/manuals/:id/duplicate
      def duplicate
        copy = nil

        Manual.transaction do
          copy = Manual.create!(
            title: duplicate_title(@manual.title),
            description: @manual.description,
            tag_ids: @manual.tag_ids
          )

          copy.thumbnail.attach(@manual.thumbnail.blob) if @manual.thumbnail.attached?

          @manual.steps.each do |step|
            new_step = copy.steps.create!(
              title: step.title,
              description: step.description,
              position: step.position
            )
            new_step.image.attach(step.image.blob) if step.image.attached?
          end
        end

        render json: manual_json(copy.reload), status: :created
      rescue ActiveRecord::RecordInvalid => e
        render json: { errors: e.record.errors.full_messages }, status: :unprocessable_entity
      end

      private

      # image_search / image_annotate 共通の画像バリデーション。
      # 問題があればレスポンスを描画して truthy を返す（呼び出し側は return if ... で早期returnする）。
      def render_image_validation_error
        unless params[:image_base64].present? && params[:image_media_type].present?
          render json: { error: "画像が必要です" }, status: :unprocessable_entity
          return true
        end

        unless ALLOWED_IMAGE_TYPES.include?(params[:image_media_type])
          render json: { error: "対応していない画像形式です" }, status: :unprocessable_entity
          return true
        end

        encoded_image = params[:image_base64].to_s
        if encoded_image.bytesize > MAX_IMAGE_BASE64_BYTES
          render json: { error: "画像サイズが大きすぎます" }, status: :unprocessable_entity
          return true
        end

        begin
          decoded_size = Base64.strict_decode64(encoded_image).bytesize
        rescue ArgumentError
          render json: { error: "画像データの形式が不正です" }, status: :unprocessable_entity
          return true
        end

        if decoded_size > MAX_IMAGE_BYTES
          render json: { error: "画像サイズが大きすぎます" }, status: :unprocessable_entity
          return true
        end

        false
      end

      # 画像検索・チャット検索のダミーLLMに渡すマニュアル一覧。
      # マニュアル本体の説明だけでなく各ステップの内容も含めないと、
      # 「概要には書かれていないが特定のステップには書かれている内容」を
      # 正しく判定できない。
      def manuals_for_dummy_search
        Manual.includes(:steps).all.map { |m|
          {
            id: m.id,
            title: m.title,
            description: m.description,
            steps: m.steps.order(:position).map { |s| { title: s.title, description: s.description } }
          }
        }
      end

      def duplicate_title(title)
        base = title.to_s.strip
        suffix = "のコピー"
        max_length = 50
        candidate = "#{base}#{suffix}"
        return candidate if candidate.length <= max_length

        trimmed_base = base[0, max_length - suffix.length]
        "#{trimmed_base}#{suffix}"
      end

      def manual_json(manual)
        {
          id: manual.id,
          title: manual.title,
          description: manual.description,
          tags: manual.tags,
          steps: manual.steps.map { |step|
            {
              id: step.id,
              title: step.title,
              description: step.description,
              position: step.position,
              image_url: step.image.attached? ? url_for(step.image) : nil
            }
          },
          updated_at: manual.updated_at,
          thumbnail_url: manual.thumbnail.attached? ? url_for(manual.thumbnail) : nil
        }
      end

      def set_manual
        @manual = Manual.includes(:tags, :steps).with_attached_thumbnail.find(params[:id])
      rescue ActiveRecord::RecordNotFound
        render json: { error: 'Manual not found' }, status: :not_found
      end

      def attach_step_images_on_create
        return unless params[:step_images].present?

        params[:step_images].each do |position, image|
          step = @manual.steps.find_by(position: position.to_i)
          next unless step && image.present? && image != "null"

          step.image.attach(image)
        end
      end

      def manual_params
        # tag_namesからtag_idsに変換
        if params[:manual][:tag_names].present?
          tag_ids = params[:manual][:tag_names].map do |name|
            Tag.find_or_create_by!(name: name).id
          end
          params[:manual][:tag_ids] = tag_ids
          params[:manual].delete(:tag_names)  # tag_namesを削除
        end
        
        # steps_attributesがJSON文字列の場合はパース
        if params[:manual][:steps_attributes].is_a?(String)
          params[:manual][:steps_attributes] = JSON.parse(params[:manual][:steps_attributes])
        end
        
        params.require(:manual).permit(
          :title,
          :description,
          :thumbnail,
          tag_ids: [],
          steps_attributes: [:id, :title, :description, :position, :_destroy]
        )
      end
    end
  end
end
