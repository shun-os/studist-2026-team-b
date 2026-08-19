class CreateEngagementTables < ActiveRecord::Migration[8.1]
  def change
    create_table :bookmarks do |t|
      t.references :manual, null: false, foreign_key: true
      t.string :viewer_id, null: false
      t.timestamps
    end
    add_index :bookmarks, [:manual_id, :viewer_id], unique: true
    add_index :bookmarks, :viewer_id

    create_table :good_jobs do |t|
      t.references :manual, null: false, foreign_key: true
      t.string :viewer_id, null: false
      t.timestamps
    end
    add_index :good_jobs, [:manual_id, :viewer_id], unique: true
    add_index :good_jobs, :viewer_id

    create_table :comments do |t|
      t.references :manual, null: false, foreign_key: true
      t.references :step, foreign_key: true
      t.string :viewer_id, null: false
      t.string :author_name, null: false, default: "ゲストユーザー"
      t.string :body, null: false, limit: 200
      t.timestamps
    end
    add_index :comments, [:manual_id, :created_at]
    add_index :comments, :viewer_id
  end
end
