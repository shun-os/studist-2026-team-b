Rails.application.routes.draw do
  namespace :api do
    namespace :v1 do
      post "manuals/search", to: "manual_search#create"
      resources :manuals, only: [:index, :show, :create, :update, :destroy] do
        collection do
          post :image_search
          post :chat_search
          post :image_annotate
        end
        member do
          post :duplicate
        end
        resource :engagement, only: [:show], controller: 'engagement'
        post 'bookmarks/toggle', to: 'engagement#toggle_bookmark'
        post 'good_jobs/toggle', to: 'engagement#toggle_good_job'
        resources :comments, only: [:create, :destroy]
      end
      resources :bookmarks, only: [:index]
      post "studio/analyze", to: "studio#analyze"
      post "studio/annotate_image", to: "studio#annotate_image"
      post "studio/annotate_images", to: "studio#annotate_images"
    end
  end
end
