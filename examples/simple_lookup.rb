# Usage: CPFHUB_API_KEY=your_key ruby examples/simple_lookup.rb 12345678909
require "cpfhub"

client = CPFHub.new(api_key: ENV.fetch("CPFHUB_API_KEY"))
cpf = ARGV[0] || "12345678909"

begin
  person = client.lookup(cpf) # 1 credit if found
  puts "Name: #{person.name}"
  puts "Gender: #{person.gender}"
  puts "Birth date: #{person.birth_date}"
rescue CPFHub::NotFoundError
  puts "CPF not found (not billed)"
rescue CPFHub::Error => e
  puts "Error #{e.status}: #{e.message}"
end
