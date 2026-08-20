Rails.application.routes.draw do
  namespace :api do
    namespace :v1 do
      post "manuals/search", to: "manual_search#create"
      resources :manuals, only: [:index, :show, :create, :update] do
        resource :engagement, only: [:show], controller: 'engagement'
        post 'bookmarks/toggle', to: 'engagement#toggle_bookmark'
        post 'good_jobs/toggle', to: 'engagement#toggle_good_job'
        resources :comments, only: [:create, :destroy]
      end
      resources :bookmarks, only: [:index]
    end
  end
end
