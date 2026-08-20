# Proxy mode serves files through Rails (no redirect to storage).
# It is only required for canvas/fetch from the Vite dev server (port 3000).
if Rails.env.development?
  Rails.application.config.active_storage.resolve_model_to_route = :rails_storage_proxy
end
