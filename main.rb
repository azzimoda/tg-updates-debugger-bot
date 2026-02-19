# frozen_string_literal: true

require 'json'
require 'logger'
require 'pp'

require 'dotenv/load'
require 'telegram/bot'

def log
  @log ||= Logger.new $stdout
end

Dotenv.load

def extract_dates(hash, dates: [])
  hash.each_with_object(dates) do |(k, v), acc|
    if k == :date then acc << v
    elsif v.is_a?(Hash) then dates.concat extract_dates(v)
    end
  end
end

def debug_update(update)
  hash = update.to_h
  pretty = hash.pretty_inspect
  dates_text = extract_dates(hash).map { "`#{it}` : `#{Time.at(it).strftime('%Y-%m-%d %H:%M:%S')}`" }
  log.debug "Handling update:\n#{pretty}"

  <<~TEXT
    ```ruby
    #{pretty}
    ```

    Dates:
    #{dates_text.join("\n")}
  TEXT
end

# Bot
class Bot
  attr_reader :bot

  def run
    log.info 'Initializing bot...'
    Telegram::Bot::Client.run(ENV['TG_BOT_TOKEN']) do |b|
      @bot = b
      log.info 'Bot started'
      bot.listen { handle_update it }
    rescue Interrupt
      puts
      log.warn 'Bot stopped'
    end
  end

  def handle_update(update)
    text = debug_update update
    case update
    when Telegram::Bot::Types::Message then handle_message update, text
    when Telegram::Bot::Types::CallbackQuery then handle_callback_query update, text
    else log.warn "Unhandled update type: #{update.class}"
    end
  end

  def handle_message(message, text)
    bot.api.send_message chat_id: message.chat.id, text: text, parse_mode: 'MarkdownV2'
    handle_start message if message.text == '/start'
  rescue StandardError => e
    handle_exception e, text, message
  end

  def handle_start(message)
    text = <<~MARKDOWN
      Hello, #{message.from.first_name}!
      With me you can get full debug information about any Telegram Bot API update:
      + Messages with Photos or Videos
      + Audio and Short Video messages
      + Callback Queries
      + Inline Queries
    MARKDOWN
    markup = { inline_keyboard: [[{ text: 'Debug', callback_data: 'debug' }]] }.to_json
    bot.api.send_message(chat_id: message.chat.id, text: text, reply_markup: markup)
  end

  def handle_callback_query(query, text)
    bot.api.answer_callback_query(callback_query_id: query.id, text: 'Callback Query')
    bot.api.send_message(
      chat_id: query.message.chat.id,
      text: text,
      parse_mode: 'MarkdownV2',
      reply_to_message_id: query.message.message_id
    )
  rescue Telegram::Bot::Exceptions::ResponseError => e
    handle_exception e, text, query.message
  end

  def handle_exception(err, text, message)
    log.error "Error sending message: #{err.message}"
    log.error "Text: #{text}"
    bot.api.send_message(
      chat_id: message.chat.id,
      text: "An error occurred:\n```\n#{err.message}\n```",
      parse_mode: 'MarkdownV2'
    )
  end
end

Bot.new.run
