module Api
  module V1
    class CommentsController < ApplicationController
      include ViewerIdentifiable
      before_action :set_manual
      before_action :set_comment, only: [:destroy]

      # POST /api/v1/manuals/:manual_id/comments
      def create
        vid = require_viewer_id!
        return unless vid

        comment = @manual.comments.build(comment_params.merge(viewer_id: vid))

        if comment.save
          render json: serialize_comment(comment, vid), status: :created
        else
          render json: { errors: comment.errors.full_messages }, status: :unprocessable_entity
        end
      end

      # DELETE /api/v1/manuals/:manual_id/comments/:id
      def destroy
        vid = require_viewer_id!
        return unless vid

        unless @comment.viewer_id == vid
          render json: { error: 'Forbidden' }, status: :forbidden
          return
        end

        @comment.destroy!
        head :no_content
      end

      private

      def set_manual
        @manual = Manual.find(params[:manual_id])
      rescue ActiveRecord::RecordNotFound
        render json: { error: 'Manual not found' }, status: :not_found
      end

      def set_comment
        @comment = @manual.comments.find(params[:id])
      rescue ActiveRecord::RecordNotFound
        render json: { error: 'Comment not found' }, status: :not_found
      end

      def comment_params
        params.require(:comment).permit(:body, :author_name, :step_id)
      end

      def serialize_comment(comment, vid)
        {
          id: comment.id,
          body: comment.body,
          author_name: comment.author_name,
          step_id: comment.step_id,
          step_title: comment.step&.title,
          created_at: comment.created_at,
          is_mine: vid.present? && comment.viewer_id == vid
        }
      end
    end
  end
end
