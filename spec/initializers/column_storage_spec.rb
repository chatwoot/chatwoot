require 'rails_helper'

RSpec.describe ColumnStorage do
  let(:connection) { ActiveRecord::Base.connection }
  let(:schema) do
    stream = StringIO.new
    ActiveRecord::SchemaDumper.dump(ActiveRecord::Base.connection_pool, stream)
    stream.string
  end

  it 'records another column after it is stored in the row' do
    expect(connection.column_stored_in_row?(:article_embeddings, :embedding)).to be(false)

    connection.store_column_in_row(:article_embeddings, :embedding)

    expect(connection.column_stored_in_row?(:article_embeddings, :embedding)).to be(true)
    expect(schema).to include('  store_column_in_row "article_embeddings", "embedding"')
  end
end
