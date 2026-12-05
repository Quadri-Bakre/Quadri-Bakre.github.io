# Checks every picture in the site for hidden data before it goes live:
#   - Content Credentials (C2PA), which can name the tool that made or saved the file
#   - GPS location
#   - camera or phone details (make, model, serial number, lens, date taken)
# Any of these fails the check. Other metadata (for example Canva or editor
# notes) is listed as a note so I can decide whether to clean it.
#
# Run it from the website folder:   ruby tools/check-images.rb
# Check particular files instead:   ruby tools/check-images.rb path/to/photo.jpg
# GitHub runs it before every build, so a picture that fails never goes live.

EXTENSIONS = %w[jpg jpeg png gif webp avif heic heif tif tiff ico svg pdf].freeze
SKIP_DIRS  = %w[_site .jekyll-cache .git vendor node_modules .bundle].freeze

GPS_IFD  = 0x8825
EXIF_IFD = 0x8769
CAMERA_TAGS = {
  0x010F => "camera make", 0x0110 => "camera model", 0x9003 => "date taken",
  0xA431 => "camera serial number", 0xA433 => "lens make",
  0xA434 => "lens model", 0xA435 => "lens serial number"
}.freeze

def u16(s, i, le) = s.byteslice(i, 2).unpack1(le ? "v" : "n")
def u32(s, i, le) = s.byteslice(i, 4).unpack1(le ? "V" : "N")

# Reads one TIFF directory and returns its tags as { tag => value_or_offset }
def read_ifd(tiff, offset, le)
  return {} if offset.nil? || offset <= 0 || offset + 2 > tiff.bytesize
  count = u16(tiff, offset, le)
  tags = {}
  count.times do |n|
    e = offset + 2 + n * 12
    break if e + 12 > tiff.bytesize
    tags[u16(tiff, e, le)] = u32(tiff, e + 8, le)
  end
  tags
end

# Looks inside an EXIF block for GPS and camera details
def exif_findings(tiff)
  le = tiff.start_with?("II")
  return [] unless tiff.start_with?("II*\0", "MM\0*")
  ifd0 = read_ifd(tiff, u32(tiff, 4, le), le)
  exif = read_ifd(tiff, ifd0[EXIF_IFD], le)
  found = []
  if ifd0.key?(GPS_IFD)
    gps = read_ifd(tiff, ifd0[GPS_IFD], le)
    found << (gps.keys.any? { |k| k.between?(1, 4) } ? "GPS location" : "GPS data")
  end
  CAMERA_TAGS.each { |tag, name| found << name if ifd0.key?(tag) || exif.key?(tag) }
  found
rescue StandardError
  ["unreadable EXIF block"]
end

def jpeg_blocks(data)
  blocks = { exif: [], xmp: [], c2pa: false }
  i = 2
  while i + 4 <= data.bytesize && data.getbyte(i) == 0xFF
    marker = data.getbyte(i + 1)
    break if marker == 0xDA || marker == 0xD9
    len = data.byteslice(i + 2, 2).unpack1("n")
    body = data.byteslice(i + 4, len - 2).to_s
    case marker
    when 0xE1
      blocks[:exif] << body.byteslice(6..) if body.start_with?("Exif\0\0")
      blocks[:xmp] << body if body.start_with?("http://ns.adobe.com/xap/1.0/")
    when 0xEB then blocks[:c2pa] = true   # APP11 holds JUMBF, which is where C2PA lives
    end
    i += 2 + len
  end
  blocks
end

def png_blocks(data)
  blocks = { exif: [], xmp: [], c2pa: false, other: [] }
  i = 8
  while i + 8 <= data.bytesize
    len = data.byteslice(i, 4).unpack1("N")
    type = data.byteslice(i + 4, 4)
    body = data.byteslice(i + 8, len).to_s
    case type
    when "caBX" then blocks[:c2pa] = true
    when "eXIf" then blocks[:exif] << body
    when "iTXt", "tEXt", "zTXt"
      key = body.split("\0").first.to_s
      key == "XML:com.adobe.xmp" ? blocks[:xmp] << body : blocks[:other] << "#{type} #{key}"
    end
    break if type == "IEND"
    i += 12 + len
  end
  blocks
end

def webp_blocks(data)
  blocks = { exif: [], xmp: [], c2pa: false }
  i = 12
  while i + 8 <= data.bytesize
    type = data.byteslice(i, 4)
    len = data.byteslice(i + 4, 4).unpack1("V")
    body = data.byteslice(i + 8, len).to_s
    case type
    when "EXIF" then blocks[:exif] << (body.start_with?("Exif\0\0") ? body.byteslice(6..) : body)
    when "XMP " then blocks[:xmp] << body
    when "C2PA" then blocks[:c2pa] = true
    end
    i += 8 + len + (len.odd? ? 1 : 0)
  end
  blocks
end

def check(path)
  data = File.binread(path)
  problems = []
  notes = []

  blocks =
    if data.start_with?("\xFF\xD8".b) then jpeg_blocks(data)
    elsif data.start_with?("\x89PNG\r\n\x1A\n".b) then png_blocks(data)
    elsif data.start_with?("RIFF") && data.byteslice(8, 4) == "WEBP" then webp_blocks(data)
    else { exif: [], xmp: [], c2pa: false }
    end

  # Icons can hold PNG images inside them; check each one
  if path.downcase.end_with?(".ico")
    data.enum_for(:scan, "\x89PNG\r\n\x1A\n".b).each do
      inner = png_blocks(data.byteslice(Regexp.last_match.begin(0)..))
      blocks[:c2pa] ||= inner[:c2pa]
      blocks[:exif].concat(inner[:exif])
      blocks[:xmp].concat(inner[:xmp])
    end
  end

  # Any other format (HEIC, TIFF, PDF and so on): look for an EXIF block anywhere
  if blocks[:exif].empty? && (idx = data.index("Exif\0\0".b))
    blocks[:exif] << data.byteslice(idx + 6..)
  end

  # Content Credentials: the block itself, or its usual labels in any file type
  c2pa_text = data.include?("urn:c2pa") || data.include?("c2pa:manifest") ||
              data.include?("c2pa.org") || (data.include?("c2pa") && data.include?("jumb"))
  problems << "Content Credentials (C2PA)" if blocks[:c2pa] || c2pa_text

  blocks[:exif].each { |tiff| problems.concat(exif_findings(tiff)) }

  xmp = blocks[:xmp].join
  text = data.valid_encoding? ? data : data.b
  problems << "GPS location (XMP)" if xmp.include?("GPS") || text.include?("GPSLatitude") || text.include?("exif:GPS")
  problems << "camera details (XMP)" if xmp =~ /tiff:(Make|Model)|aux:(SerialNumber|Lens)|exifEX:(BodySerial|Lens)/

  notes << "EXIF block (no location or camera details)" if !blocks[:exif].empty? && problems.empty?
  notes << "XMP metadata" unless blocks[:xmp].empty?
  notes.concat(blocks[:other].to_a)

  [problems.uniq, notes.uniq]
end

files =
  if ARGV.empty?
    Dir.glob("**/*.{#{EXTENSIONS.join(',')}}", File::FNM_CASEFOLD)
       .reject { |f| SKIP_DIRS.any? { |d| f == d || f.start_with?("#{d}/") } }
       .sort
  else
    ARGV
  end

failed = 0
files.each do |f|
  problems, notes = check(f)
  if problems.any?
    failed += 1
    puts "FAIL  #{f}: #{problems.join(', ')}"
  elsif notes.any?
    puts "note  #{f}: #{notes.join(', ')}"
  end
end

if failed.positive?
  puts "\n#{failed} of #{files.size} pictures carry hidden data. Save clean copies and try again."
  puts "See section 4.10 of the maintenance guide."
  exit 1
else
  puts "All #{files.size} pictures are free of Content Credentials, GPS and camera details."
end
