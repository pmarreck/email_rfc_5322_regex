# frozen_string_literal: true

# RFC 5322 Email Validation Regex in Ruby

# SPDX-License-Identifier: MIT
# Copyright (c) 2013-2026 Peter R. Marreck

module RFC5322
  @lock = Mutex.new

  def self.reload!
    @lock.synchronize do
      @source = read_source.freeze
      @patterns = {}
    end
    nil
  end

  def self.pattern(profile = :addr)
    @lock.synchronize { @patterns[profile] ||= compile(profile) }
  end

  def self.read_source
    File.read(File.join(__dir__, "email.regex"), encoding: "UTF-8")
  end

  def self.compile(profile)
    source = case profile
             when :addr then @source
             when :mailbox, :legacy, :app
               switch = "(?<#{profile}>){0}"
               raise "missing profile" unless @source.include?(switch)
               @source.sub(switch, "(?<#{profile}>){1}")
             else raise ArgumentError, "unknown profile"
             end
    Regexp.new(source, Regexp::EXTENDED).freeze
  end
  private_class_method :read_source, :compile

  reload!
end
