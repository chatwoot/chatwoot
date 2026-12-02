class DataExports::Conversations::RecordCursor
  # A tuple comparison lets PostgreSQL start at the timestamp index boundary, including when many records share a timestamp.
  def self.each_page(scope, size:, order:, after: nil)
    ordered = scope.reorder(created_at: order, id: order).limit(size)
    cursor = after
    loop do
      page = cursor ? ordered.where(boundary(scope.klass.arel_table, cursor, order)).to_a : ordered.to_a
      break if page.empty?

      yield page
      break if page.size < size

      cursor = [page.last.created_at, page.last.id]
    end
  end

  def self.boundary(table, values, order)
    keys = Arel::Nodes::Grouping.new([table[:created_at], table[:id]])
    position = Arel::Nodes::Grouping.new(values.map { |value| Arel::Nodes.build_quoted(value) })
    order == :asc ? Arel::Nodes::GreaterThan.new(keys, position) : Arel::Nodes::LessThan.new(keys, position)
  end
end
