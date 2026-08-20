module Api
  module V1
    class ManualSearchController < ApplicationController
      include Rails.application.routes.url_helpers

      def create
        if params[:query].to_s.strip.blank?
          render json: { error: "検索語を入力してください" }, status: :bad_request
          return
        end

        manuals = Manual.includes(:tags, :steps).to_a
        results = LocalVectorSearch.new(query: params[:query], manuals: manuals).call
        render json: { results: results.map { |result|
          manual = result[:manual]
          { id: manual.id, title: manual.title, description: manual.description, tags: manual.tags,
            updated_at: manual.updated_at, step_count: manual.steps.length,
            thumbnail_url: manual.thumbnail.attached? ? url_for(manual.thumbnail) : nil, score: result[:score] }
        } }
      rescue LocalVectorSearch::SearchError => e
        render json: { error: e.message }, status: :service_unavailable
      end
    end
  end
end
