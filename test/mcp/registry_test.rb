require "test_helper"

# Keeps the tools, their annotations and docs/mcp.md in step: adding a tool
# without a title, annotations or a row in the doc's Tools table fails here.
class McpRegistryTest < ActiveSupport::TestCase
  DOC = Rails.root.join("docs/mcp.md")

  test "every tool has a title and annotations" do
    missing = ApplicationTool.all.reject { |tool| tool.title.present? && tool.annotations.present? }

    assert_empty missing.map(&:tool_name), "These tools need a `title` and `annotations(...)` (see ApplicationTool::READS and WRITES)"
  end

  test "every tool has a row in docs/mcp.md" do
    undocumented = tool_names - documented_tools

    assert_empty undocumented, "Add a row to the Tools table in docs/mcp.md for each of these"
  end

  test "docs/mcp.md names no tool that doesn't exist" do
    stale = documented_tools - tool_names

    assert_empty stale, "docs/mcp.md lists tools the server doesn't have"
  end

  test "the doc's reads-or-writes column matches each tool's annotations" do
    rows = doc_rows.to_h { |name, kind| [name, kind.start_with?("read")] }

    ApplicationTool.all.select(&:annotations).each do |tool|
      assert_equal tool.annotations.read_only_hint, rows[tool.tool_name], "#{tool.tool_name}: the doc and readOnlyHint disagree"
    end
  end

  private

  def tool_names
    ApplicationTool.all.map(&:tool_name)
  end

  def documented_tools
    doc_rows.map(&:first)
  end

  # [[tool name, reads-or-writes cell], ...] from the Tools table.
  def doc_rows
    DOC.read.scan(/^\| `(\w+)` \| ([^|]+) \|/).map { |name, kind| [name, kind.strip] }
  end
end
