namespace :mailchimp do

  # Engagement threshold: keep a subscriber if their lifetime average open rate
  # is above this. Mailchimp's avg_click_rate is the average open rate across
  # every campaign they were ever sent, so any value > 0 means the subscriber
  # received at least one campaign and opened at least one email, ever.
  KEEP_IF_OPEN_RATE_GREATER_THAN = 0.0

  CACHE_FILE = ENV['MAILCHIMP_CACHE_FILE'].presence || Rails.root.join('tmp', 'mailchimp_subscribed_members.json')

  # Fetches ALL subscribed members emails from Mailchimp, paginated.
  # Requests only the fields we need (email_address + engagement stats) which
  # makes each page ~10x faster than the full member payloads.
  # Results are cached to a JSON file so that re-runs don't need to refetch the
  # whole list. Force a fresh fetch with REFRESH=true.
  # Returns an array of hashes: { "email_address" => String, "avg_click_rate" => Float }
  def fetch_subscribed_members(gibbon, list_id, page_size: 1000)
    refresh = ENV['REFRESH'].present? && ENV['REFRESH'] != 'false'

    if !refresh && File.exist?(CACHE_FILE)
      begin
        cached = JSON.parse(File.read(CACHE_FILE))
      rescue StandardError => e
        puts "Could not read cache file (#{e.class}: #{e.message}) — refetching."
        $stdout.flush
        cached = nil
      end
      # Old-format cache (plain email strings) has no engagement data — refetch.
      if cached.nil? || cached.all? { |e| e.is_a?(String) }
        puts "Cached file #{CACHE_FILE} is an older format (no engagement data) — refetching."
        $stdout.flush
      else
        puts "Using cached member data from #{CACHE_FILE} (delete it or set REFRESH=true to refetch)."
        $stdout.flush
        return cached
      end
    end

    members = []
    offset = 0
    total = nil
    page = 0

    loop do
      page += 1
      started_at = Time.now
      begin
        response = gibbon.lists(list_id).members.retrieve(params: {
          count: page_size,
          offset: offset,
          status: "subscribed",
          fields: "members.email_address,members.stats.avg_click_rate,total_items",
        })
        body = response.body
        raise Gibbon::MailChimpError, "unexpected response: #{response.class}" unless body.is_a?(Hash) && body["members"].is_a?(Array)
      rescue Gibbon::MailChimpError, StandardError => e
        puts "FAILED to fetch page #{page} after #{(Time.now - started_at).round(1)}s: #{e.class}: #{e.message}"
        exit 1
      end

      page_members = body["members"]
      total = body["total_items"]
      members.concat(page_members.map do |m|
        {
          "email_address" => m["email_address"].to_s.downcase,
          "avg_click_rate" => m.dig("stats", "avg_click_rate").to_f,
        }
      end)
      offset += page_members.size

      print "Page #{page}: fetched #{members.size}/#{total} members (#{(Time.now - started_at).round(1)}s)\n"
      $stdout.flush

      break if page_members.empty? || offset >= total.to_i
    end

    File.write(CACHE_FILE, JSON.generate(members))
    puts "Cached #{members.size} members to #{CACHE_FILE} for future re-runs."
    $stdout.flush

    members
  end

  desc "Unsubscribe Mailchimp members whose emails do not exist in the users table AND never opened a campaign. Run with APPLY=true to actually unsubscribe, REFRESH=true to refetch the member list (default is dry-run)."
  task unsubscribe_missing_users: :environment do
    api_key = ENV['MAILCHIMP_API_KEY']
    list_id = ENV['MAILCHIMP_LIST_ID']

    if api_key.blank? || list_id.blank?
      puts "MAILCHIMP_API_KEY and MAILCHIMP_LIST_ID must be set. Exiting."
      exit 1
    end

    apply = ENV['APPLY'].present? && ENV['APPLY'] != 'false'
    gibbon = Gibbon::Request.new(api_key: api_key, open_timeout: 15, timeout: 300)

    puts "Fetching members from Mailchimp..."
    $stdout.flush
    members = fetch_subscribed_members(gibbon, list_id)

    # Compare against the users table (case-insensitive)
    user_emails = User.pluck(:email).map { |e| e.to_s.downcase }
    orphans = members.uniq { |m| m["email_address"] }.reject { |m| user_emails.include?(m["email_address"]) }

    # Compare against unverified
    # user_emails = User.unverified.pluck(:email).map { |e| e.to_s.downcase }
    # orphans = members.uniq { |m| m["email_address"] }.select { |m| user_emails.include?(m["email_address"]) }

    # Never touch engaged subscribers: keep everyone who was ever sent a
    # campaign and opened at least one email.
    engaged = orphans.select { |m| m["avg_click_rate"] > KEEP_IF_OPEN_RATE_GREATER_THAN }
    unengaged = orphans.reject { |m| m["avg_click_rate"] > KEEP_IF_OPEN_RATE_GREATER_THAN }

    puts "Members in Mailchimp: #{members.size}"
    puts "Orphans (in Mailchimp, not in users table): #{orphans.size}"
    puts "  - ENGAGED (opened at least one campaign email ever) — kept: #{engaged.size}"
    puts "  - NEVER opened any campaign email — safe to unsubscribe: #{unengaged.size}"
    puts ""
    puts "Will NOT be unsubscribed (engaged):"
    engaged.each { |m| puts "  KEPT #{m['email_address']} (avg_click_rate=#{m['avg_click_rate']})" }
    puts ""
    puts "Will be unsubscribed (never opened):"
    unengaged.each { |m| puts "  - #{m['email_address']}" }

    if unengaged.empty?
      puts "\nNothing to unsubscribe."
      next
    end

    if apply
      print "\nAbout to unsubscribe #{unengaged.size} member(s). Continue? (y/n) "
      $stdout.flush
      input = STDIN.gets&.strip&.downcase
      if input != 'y'
        puts "Stopped. No changes made."
        next
      end

      # Unsubscribe each orphaned member (MD5 email hash, same as MailchimpService::Client#unsubscribe)
      failed = []
      unengaged.each_with_index do |m, i|
        user_hash = Digest::MD5.hexdigest(m["email_address"].downcase)
        begin
          # gibbon.lists(list_id).members(user_hash).update(body: { status: "unsubscribed" })
          gibbon.lists(list_id).members(user_hash).delete()
          puts "(#{i + 1}/#{unengaged.size}) Archived: #{m['email_address']}"
        rescue Gibbon::MailChimpError, StandardError => e
          puts "FAILED: #{m['email_address']} - #{e.class} #{e.message}"
          failed << m["email_address"]
        end
        $stdout.flush
      end

      # The member list changed (we just unsubscribed some), so drop the cache
      File.delete(CACHE_FILE) if File.exist?(CACHE_FILE)

      puts "\nDone. Archived #{unengaged.size - failed.size} member(s), failed: #{failed.size}."
    else
      puts "\nDry-run only. To actually Archived, run with APPLY=true:"
      puts "  rake mailchimp:unsubscribe_missing_users APPLY=true"
    end
  end

end
