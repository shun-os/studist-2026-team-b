module ViewerIdentifiable
  extend ActiveSupport::Concern

  private

  def viewer_id
    request.headers['X-Viewer-Id'].presence
  end

  def require_viewer_id!
    return viewer_id if viewer_id.present?

    render json: { error: 'X-Viewer-Id header is required' }, status: :bad_request
    nil
  end
end
