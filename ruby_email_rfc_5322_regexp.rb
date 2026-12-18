# frozen_string_literal: true

# RFC 5322 Email Validation Regex in Ruby

# This work is released under the BSD 3-Clause License
# http://choosealicense.com/licenses/bsd-3-clause/
# Copyleft (ɔ) 2013, Peter R. Marreck
# All rights reserved.
# 
# Redistribution and use in source and binary forms, with or without modification,
# are permitted provided that the following conditions are met:
# 
#   Redistributions of source code must retain the above copyright notice, this
#   list of conditions and the following disclaimer.
# 
#   Redistributions in binary form must reproduce the above copyright notice, this
#   list of conditions and the following disclaimer in the documentation and/or
#   other materials provided with the distribution.
# 
#   Neither the name of the {organization} nor the names of its
#   contributors may be used to endorse or promote products derived from
#   this software without specific prior written permission.
# 
# THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS "AS IS" AND
# ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT LIMITED TO, THE IMPLIED
# WARRANTIES OF MERCHANTABILITY AND FITNESS FOR A PARTICULAR PURPOSE ARE
# DISCLAIMED. IN NO EVENT SHALL THE COPYRIGHT HOLDER OR CONTRIBUTORS BE LIABLE FOR
# ANY DIRECT, INDIRECT, INCIDENTAL, SPECIAL, EXEMPLARY, OR CONSEQUENTIAL DAMAGES
# (INCLUDING, BUT NOT LIMITED TO, PROCUREMENT OF SUBSTITUTE GOODS OR SERVICES;
# LOSS OF USE, DATA, OR PROFITS; OR BUSINESS INTERRUPTION) HOWEVER CAUSED AND ON
# ANY THEORY OF LIABILITY, WHETHER IN CONTRACT, STRICT LIABILITY, OR TORT
# (INCLUDING NEGLIGENCE OR OTHERWISE) ARISING IN ANY WAY OUT OF THE USE OF THIS
# SOFTWARE, EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE.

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
    profile = profile.to_sym if profile.is_a?(String)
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
