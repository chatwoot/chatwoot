lib = File.expand_path('lib', __dir__)
$LOAD_PATH.unshift(lib) unless $LOAD_PATH.include?(lib)

Gem::Specification.new do |gem|
  gem.name = 'administrate-field-belongs_to_search'
  # Vendored from the upstream 0.10.0 release (unmaintained; last release pinned
  # `rails < 8.0`, even though the gem's ~90 lines of code need nothing from
  # Rails 7 or 8 specifically). See vendor/gems/administrate-field-belongs_to_search/README.md
  # for why this lives here instead of being pulled from rubygems.
  gem.version = '0.10.0.local1'.freeze
  gem.authors = ['Fishbrain']
  gem.email = ['support@fishbrain.com']
  gem.homepage = 'https://github.com/fishbrain/administrate-field-belongs_to_search'
  gem.summary = 'Plugin that adds search capabilities to belongs_to associations for Administrate'
  gem.license = 'MIT'

  gem.require_paths = %w[lib]
  gem.files = Dir.chdir(__dir__) { Dir['lib/**/*', 'app/**/*', '*.md', 'LICENSE'].select { |f| File.file?(f) } }

  gem.add_dependency 'administrate', '>= 0.3'
  gem.add_dependency 'jbuilder', '~> 2'
  gem.add_dependency 'rails', '>= 4.2'
  gem.add_dependency 'selectize-rails', '~> 0.6'

  gem.add_development_dependency 'coveralls', '~> 0'
  gem.add_development_dependency 'factory_girl', '~> 4.8'
  gem.add_development_dependency 'rake', '~> 13.0'
  gem.add_development_dependency 'rspec', '~> 3.4'
  gem.add_development_dependency 'rubocop', '~> 0.76.0'
  gem.add_development_dependency 'simplecov', '~> 0'
  gem.add_development_dependency 'sqlite3', '~> 1.3'

  gem.description = <<-DESCRIPTION
  Add support to search through (potentially large) belongs_to associations in your Administrate dashboards.
  DESCRIPTION
end
