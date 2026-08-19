module Api
  module V1
    class EngagementController < ApplicationController
      include ViewerIdentifiable
      before_action :set_manual

      # GET /api/v1/manuals/:manual_id/engagement
      def show
        vid = viewer_id
        render json: engagement_payload(vid)
      end

      # POST /api/v1/manuals/:manual_id/bookmarks/toggle
      def toggle_bookmark
        vid = require_viewer_id!
        return unless vid

        bookmark = @manual.bookmarks.find_by(viewer_id: vid)
        if bookmark
          bookmark.destroy!
          bookmarked = false
        else
          @manual.bookmarks.create!(viewer_id: vid)
          bookmarked = true
        end

        render json: { bookmarked: bookmarked }
      end

      # POST /api/v1/manuals/:manual_id/good_jobs/toggle
      def toggle_good_job
        vid = require_viewer_id!
        return unless vid

        good_job = @manual.good_jobs.find_by(viewer_id: vid)
        if good_job
          good_job.destroy!
          good_job_by_me = false
        else
          @manual.good_jobs.create!(viewer_id: vid)
          good_job_by_me = true
        end

        render json: {
          good_job_by_me: good_job_by_me,
          good_job_count: @manual.good_jobs.count
        }
      end

      private

      def set_manual
        @manual = Manual.find(params[:manual_id])
      rescue ActiveRecord::RecordNotFound
        render json: { error: 'Manual not found' }, status: :not_found
      end

      def engagement_payload(vid)
        comments = @manual.comments.recent_first.includes(:step)
        {
          bookmarked: vid.present? && @manual.bookmarks.exists?(viewer_id: vid),
          good_job_count: @manual.good_jobs.count,
          good_job_by_me: vid.present? && @manual.good_jobs.exists?(viewer_id: vid),
          comment_count: comments.count,
          comments: comments.map { |comment| serialize_comment(comment, vid) }
        }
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
