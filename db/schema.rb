# This file is auto-generated from the current state of the database. Instead
# of editing this file, please use the migrations feature of Active Record to
# incrementally modify your database, and then regenerate this schema definition.
#
# This file is the source Rails uses to define your schema when running `bin/rails
# db:schema:load`. When creating a new database, `bin/rails db:schema:load` tends to
# be faster and is potentially less error prone than running all of your
# migrations from scratch. Old migrations may fail to apply correctly if those
# migrations use external dependencies or application code.
#
# It's strongly recommended that you check this file into your version control system.

ActiveRecord::Schema[8.1].define(version: 2025_08_19_000001) do
  create_table "active_storage_attachments", force: :cascade do |t|
    t.bigint "blob_id", null: false
    t.datetime "created_at", null: false
    t.string "name", null: false
    t.bigint "record_id", null: false
    t.string "record_type", null: false
    t.index ["blob_id"], name: "index_active_storage_attachments_on_blob_id"
    t.index ["record_type", "record_id", "name", "blob_id"], name: "index_active_storage_attachments_uniqueness", unique: true
  end

  create_table "active_storage_blobs", force: :cascade do |t|
    t.bigint "byte_size", null: false
    t.string "checksum"
    t.string "content_type"
    t.datetime "created_at", null: false
    t.string "filename", null: false
    t.string "key", null: false
    t.text "metadata"
    t.string "service_name", null: false
    t.index ["key"], name: "index_active_storage_blobs_on_key", unique: true
  end

  create_table "active_storage_variant_records", force: :cascade do |t|
    t.bigint "blob_id", null: false
    t.string "variation_digest", null: false
    t.index ["blob_id", "variation_digest"], name: "index_active_storage_variant_records_uniqueness", unique: true
  end

  create_table "bookmarks", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.integer "manual_id", null: false
    t.datetime "updated_at", null: false
    t.string "viewer_id", null: false
    t.index ["manual_id", "viewer_id"], name: "index_bookmarks_on_manual_id_and_viewer_id", unique: true
    t.index ["manual_id"], name: "index_bookmarks_on_manual_id"
    t.index ["viewer_id"], name: "index_bookmarks_on_viewer_id"
  end

  create_table "comments", force: :cascade do |t|
    t.string "author_name", default: "ゲストユーザー", null: false
    t.string "body", limit: 200, null: false
    t.datetime "created_at", null: false
    t.integer "manual_id", null: false
    t.integer "step_id"
    t.datetime "updated_at", null: false
    t.string "viewer_id", null: false
    t.index ["manual_id", "created_at"], name: "index_comments_on_manual_id_and_created_at"
    t.index ["manual_id"], name: "index_comments_on_manual_id"
    t.index ["step_id"], name: "index_comments_on_step_id"
    t.index ["viewer_id"], name: "index_comments_on_viewer_id"
  end

  create_table "good_jobs", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.integer "manual_id", null: false
    t.datetime "updated_at", null: false
    t.string "viewer_id", null: false
    t.index ["manual_id", "viewer_id"], name: "index_good_jobs_on_manual_id_and_viewer_id", unique: true
    t.index ["manual_id"], name: "index_good_jobs_on_manual_id"
    t.index ["viewer_id"], name: "index_good_jobs_on_viewer_id"
  end

  create_table "manual_tags", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.integer "manual_id", null: false
    t.integer "tag_id", null: false
    t.datetime "updated_at", null: false
    t.index ["manual_id", "tag_id"], name: "index_manual_tags_on_manual_id_and_tag_id", unique: true
    t.index ["manual_id"], name: "index_manual_tags_on_manual_id"
    t.index ["tag_id"], name: "index_manual_tags_on_tag_id"
  end

  create_table "manuals", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.text "description"
    t.string "title", null: false
    t.datetime "updated_at", null: false
  end

  create_table "steps", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.text "description"
    t.integer "manual_id", null: false
    t.integer "position", null: false
    t.string "title", null: false
    t.datetime "updated_at", null: false
    t.index ["manual_id", "position"], name: "index_steps_on_manual_id_and_position"
    t.index ["manual_id"], name: "index_steps_on_manual_id"
  end

  create_table "tags", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.string "name", null: false
    t.datetime "updated_at", null: false
    t.index ["name"], name: "index_tags_on_name", unique: true
  end

  add_foreign_key "active_storage_attachments", "active_storage_blobs", column: "blob_id"
  add_foreign_key "active_storage_variant_records", "active_storage_blobs", column: "blob_id"
  add_foreign_key "bookmarks", "manuals"
  add_foreign_key "comments", "manuals"
  add_foreign_key "comments", "steps"
  add_foreign_key "good_jobs", "manuals"
  add_foreign_key "manual_tags", "manuals"
  add_foreign_key "manual_tags", "tags"
  add_foreign_key "steps", "manuals"
end
