require 'rails_helper'

RSpec.describe ColumnStorage do
  let(:connection) { ActiveRecord::Base.connection }
  let(:schema) do
    stream = StringIO.new
    ActiveRecord::SchemaDumper.dump(ActiveRecord::Base.connection_pool, stream)
    stream.string
  end

  # The test database is built from schema.rb, in the same way as a new installation.
  it 'stores Captain FAQ embeddings in the row in a database built from schema.rb' do
    expect(connection.column_stored_in_row?(:captain_assistant_responses, :embedding)).to be(true)
  end

  it 'keeps the Captain embedding storage when schema.rb is generated again' do
    expect(schema.scan(/^  store_column_in_row .+$/)).to eq(['  store_column_in_row "captain_assistant_responses", "embedding"'])
  end

  it 'records another column after it is stored in the row' do
    expect(connection.column_stored_in_row?(:article_embeddings, :embedding)).to be(false)

    connection.store_column_in_row(:article_embeddings, :embedding)

    expect(connection.column_stored_in_row?(:article_embeddings, :embedding)).to be(true)
    expect(schema).to include('  store_column_in_row "article_embeddings", "embedding"')
  end
end
