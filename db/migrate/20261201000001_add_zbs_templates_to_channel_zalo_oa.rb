class AddZbsTemplatesToChannelZaloOa < ActiveRecord::Migration[7.2]
  def change
    add_column :channel_zalo_oa, :zbs_templates, :jsonb, default: [], null: false
    add_column :channel_zalo_oa, :zbs_templates_synced_at, :datetime
  end
end
