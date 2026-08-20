module Api
  module V1
    class ManualSearchController < ApplicationController
      include Rails.application.routes.url_helpers

      def create
        manuals = Manual.includes(:tags, :steps).with_attached_thumbnail.to_a
        results = ClaudeManualSearch.new(query: params[:query], manuals: manuals).call
        render json: { results: results.map { |result|
          manual = result[:manual]
          { id: manual.id, title: manual.title, description: manual.description, tags: manual.tags,
            updated_at: manual.updated_at, step_count: manual.steps.length,
            thumbnail_url: manual.thumbnail.attached? ? url_for(manual.thumbnail) : nil, score: result[:score] }
        } }
      rescue ClaudeManualSearch::SearchError => e
        render json: { error: e.message }, status: :service_unavailable
      end
    end
  end
end
