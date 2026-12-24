# Script tags for the split bundle (package.json's build): application.js,
# the pieces it always needs, and the ones only some pages load
# (app/javascript/controllers/lazy.js). The pieces' names carry a hash, so
# they're read from the built application.js.
module AssetsHelper
  Pieces = Data.define(:read_at, :always, :on_demand)

  # application.js and what it imports straight away, fetched together
  # rather than one after the other. The Link headers this sends name only
  # public files, the same for everyone: Cloudflare may repeat a page's Link
  # headers to other visitors (Early Hints).
  def app_script_tags
    safe_join([
      javascript_include_tag("application", "data-turbo-track": "reload", type: "module"),
      *AssetsHelper.pieces.always.map { |file| modulepreload_tag(file) }
    ], "\n    ")
  end

  # turbo-rails fetches Action Cable by itself once a page has a live stream;
  # esbuild names that piece after its folder, @rails/actioncable/src.
  CABLE = "src".freeze

  # For a page that will need one of these soon: "table", "account" or
  # "photo" (app/javascript/bundles), or CABLE for a page with a live stream.
  def script_preload_tag(bundle)
    file = AssetsHelper.pieces.on_demand.find { |name| name.start_with?("#{bundle}-") }
    modulepreload_tag(file) if file
  end

  # In production the build never changes under a running server; in
  # development it does, so look at the file's time.
  def self.pieces
    built = Rails.root.join("app/assets/builds/application.js")
    return @pieces if @pieces && !Rails.env.development?

    read_at = built.mtime
    return @pieces if @pieces&.read_at == read_at

    script = built.read
    @pieces = Pieces.new(read_at: read_at,
                         always: script.scan(%r{(?:from|import)\s*"[^"]*?([^"/]+\.digested\.js)"}).flatten.uniq,
                         on_demand: script.scan(%r{import\(\s*"[^"]*?([^"/]+\.digested\.js)"}).flatten.uniq)
  rescue Errno::ENOENT # not built yet
    Pieces.new(read_at: nil, always: [], on_demand: [])
  end

  private

  def modulepreload_tag(file) = preload_link_tag(file, as: "script", type: "module")
end
