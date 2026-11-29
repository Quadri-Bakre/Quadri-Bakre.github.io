# Copies the newest posts from the blog (quadavpro.com) into this site,
# for the combined slideshow at /showcase/all/.
#
# GitHub runs this before every publish and once a day (see .github/workflows/pages.yml).
# To see the blog slides in your own preview, run it once from the website folder:
#   ruby tools/fetch-blog.rb
#
# It writes two things, both left out of Git (.gitignore):
#   _data/blog_showcase.json   the list of posts
#   assets/images/blog/        their cover pictures
# Visitors then load everything from quadribakre.com, never from the blog.
# If the blog can't be reached, it says so and stops without failing the publish.

require "net/http"
require "json"
require "uri"
require "fileutils"

LIST = "https://quadavpro.com/showcase.json"
ROOT = File.expand_path("..", __dir__)
DATA_FILE = File.join(ROOT, "_data", "blog_showcase.json")
IMAGE_DIR = File.join(ROOT, "assets", "images", "blog")

def download(address)
  uri = URI(address)
  5.times do
    response = Net::HTTP.get_response(uri)
    case response
    when Net::HTTPSuccess then return response.body
    when Net::HTTPRedirection then uri = URI.join(uri.to_s, response["location"])
    else raise "#{address} answered #{response.code}"
    end
  end
  raise "#{address} redirected too many times"
end

begin
  posts = JSON.parse(download(LIST))
  FileUtils.mkdir_p(IMAGE_DIR)

  posts.each do |post|
    next unless post["cover"]
    name = File.basename(URI(post["cover"]).path)
    File.binwrite(File.join(IMAGE_DIR, name), download(post["cover"]))
    post["cover"] = "/assets/images/blog/#{name}"
  end

  File.write(DATA_FILE, JSON.pretty_generate(posts))
  puts "Blog showcase: copied #{posts.length} posts."
rescue StandardError => e
  warn "Blog showcase: skipped (#{e.message}). The slideshow will show the portfolio only."
end
