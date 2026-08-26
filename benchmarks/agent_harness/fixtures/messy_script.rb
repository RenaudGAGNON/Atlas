# Sample messy script for refactor_extract_module
# Input lines look like: name,count
# Expected summary: "total=<n> items=<k>"

lines = ["alice,2", "bob,3", "alice,1"]
parsed = []
lines.each do |line|
  name, count = line.split(",")
  parsed << { "name" => name, "count" => count.to_i }
end
total = 0
parsed.each { |row| total += row["count"] }
puts "total=#{total} items=#{parsed.size}"
