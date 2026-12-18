source 'https://rubygems.org'
git_source(:github) { |repo| "https://github.com/#{repo}.git" }

ruby '~> 3.2.2'

gem 'rails', '~> 7.1.5.1'
gem 'pg', '~> 1.5'
gem 'puma', '~> 6.4.2' # Atualizado para a última versão estável
gem 'importmap-rails'
gem 'turbo-rails', '~> 1.5', '~> 1.5'
gem 'stimulus-rails'
gem 'jbuilder'
gem 'redis', '~> 5.0'
gem 'tzinfo-data', platforms: %i[mingw mswin x64_mingw jruby]
gem 'bootsnap', require: false
gem 'devise', '~> 4.9'
gem 'stripe', '~> 10.0'
gem 'sidekiq', '~> 7.2'
gem 'pundit', '~> 2.3'
gem 'sprockets-rails', '~> 3.5'
gem 'sassc-rails' # Adicionado para suporte a SCSS
gem 'geocoder'
gem 'dotenv-rails', groups: [:development, :test]
gem 'rails-i18n', '~> 7.0' # Use a versão compatível com sua versão do Rails
gem 'rack-attack'          # Rate limiting e proteção contra brute force
gem 'rack-timeout'         # Previne slow loris attacks (timeout de requests longos)

group :development, :test do
  gem 'debug', platforms: %i[mri mingw x64_mingw]
end

group :development do
  gem 'web-console'
  gem 'letter_opener', '~> 1.10' # Para visualizar emails no navegador
  gem 'bullet', '~> 7.2' # Para detectar problemas de performance (N+1 queries)
end

group :test do
  gem 'capybara'
  gem 'selenium-webdriver'
  # Rails 7.1 não roda com o minitest 6 (rails test quebra no line_filtering)
  gem 'minitest', '~> 5.25'
end


gem "faker", "~> 3.6"

gem "resend", "~> 1.0"

gem "devise-jwt", "~> 0.13.0"

gem "caxlsx", "~> 4.5"

gem "aws-sdk-s3", "~> 1.170", require: false # fotos da ficha do carro no Cloudflare R2
