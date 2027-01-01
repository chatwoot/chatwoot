# Rails has no API for column storage and does not write it to schema.rb, so a database built from schema.rb loses it.
# These additions let a migration keep a large column in the row, and make schema.rb record that choice.
module ColumnStorage
  PLAIN = 'p'.freeze

  module SchemaStatements
    # Applies to new values only. Existing values stay in TOAST until an update writes a new copy of them.
    def store_column_in_row(table_name, column_name)
      execute "ALTER TABLE #{quote_table_name(table_name)} ALTER COLUMN #{quote_column_name(column_name)} SET STORAGE PLAIN"
    end

    def column_stored_in_row?(table_name, column_name)
      columns_stored_in_row.include?([table_name.to_s, column_name.to_s])
    end

    # Fixed-length types such as integer always use PLAIN, so only variable-length columns (attlen -1) say something useful.
    def columns_stored_in_row
      classes = Arel::Table.new(:pg_class)
      attributes = Arel::Table.new(:pg_attribute)

      select_rows(
        classes.join(attributes).on(attributes[:attrelid].eq(classes[:oid]))
               .where(classes[:relname].in(tables))
               .where(attributes[:attstorage].eq(PLAIN).and(attributes[:attlen].eq(-1)))
               .order(classes[:relname], attributes[:attname])
               .project(classes[:relname], attributes[:attname])
      )
    end
  end

  module SchemaDumper
    private

    def tables(stream)
      super

      columns = @connection.columns_stored_in_row.reject { |table_name, _| ignored?(table_name) }
      return if columns.empty?

      stream.puts
      columns.each do |table_name, column_name|
        stream.puts "  store_column_in_row #{table_name.inspect}, #{column_name.inspect}"
      end
    end
  end
end

ActiveSupport.on_load(:active_record_postgresqladapter) do
  include ColumnStorage::SchemaStatements
  ActiveRecord::ConnectionAdapters::PostgreSQL::SchemaDumper.prepend(ColumnStorage::SchemaDumper)
end
