module Api
  module V1
    class BookmarksController < ApplicationController
      include ViewerIdentifiable
      include Rails.application.routes.url_helpers

      # GET /api/v1/bookmarks
      def index
        vid = require_viewer_id!
        return unless vid

        manuals = Manual
          .joins(:bookmarks)
          .includes(:tags)
          .with_attached_thumbnail
          .where(bookmarks: { viewer_id: vid })
          .order('bookmarks.created_at DESC')

        render json: manuals.map { |manual| serialize_manual(manual) }
      end

      private

      def serialize_manual(manual)
        {
          id: manual.id,
          title: manual.title,
          description: manual.description,
          tags: manual.tags,
          updated_at: manual.updated_at,
          step_count: manual.steps.count,
          thumbnail_url: manual.thumbnail.attached? ? url_for(manual.thumbnail) : nil
        }
      end
    end
  end
end
