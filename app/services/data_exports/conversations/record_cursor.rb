class DataExports::Conversations::RecordCursor
  # A tuple comparison lets PostgreSQL start at the timestamp index boundary, including when many records share a timestamp.
  def self.each_page(scope, size:, after: nil)
    ordered = scope.reorder(created_at: :asc, id: :asc).limit(size)
    cursor = after
    loop do
      page = cursor ? ordered.where(boundary(scope.klass.arel_table, cursor)).to_a : ordered.to_a
      break if page.empty?

      yield page
      break if page.size < size

      cursor = [page.last.created_at, page.last.id]
    end
  end

  def self.boundary(table, values)
    keys = Arel::Nodes::Grouping.new([table[:created_at], table[:id]])
    position = Arel::Nodes::Grouping.new(values.map { |value| Arel::Nodes.build_quoted(value) })
    Arel::Nodes::GreaterThan.new(keys, position)
  end
end
