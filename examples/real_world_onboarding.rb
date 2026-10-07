# Sign-up check with a real-time Receita Federal lookup (plain Ruby; works the same in Rails or Sidekiq).
# Usage: CPFHUB_API_KEY=your_key ruby examples/real_world_onboarding.rb 12345678909 15/06/1990
require "cpfhub"

CPFHUB = CPFHub.new(api_key: ENV.fetch("CPFHUB_API_KEY"))

def verify(cpf, birth_date)
  r = CPFHUB.lookup_realtime(cpf, birth_date) # 1.5 credits, only on success; about 1 s typical
  # Decide on situation. death_year nil is NOT proof of life.
  { approved: r.regular?, situation: r.situation, name: r.name }
rescue CPFHub::UnprocessableEntityError
  { approved: false, reason: "birth_date_mismatch" } # not billed
rescue CPFHub::TimeoutError
  { approved: false, reason: "timeout" } # may have been billed: do not retry automatically
end

p verify(ARGV[0] || "12345678909", ARGV[1] || "15/06/1990")
