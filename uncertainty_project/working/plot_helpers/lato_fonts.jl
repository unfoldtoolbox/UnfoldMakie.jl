# Lato for the study figures (Wilke ch. 21: one typeface across a document's
# figures; the analysis site's R figures use Lato). Makie's default is TeX Gyre
# Heros.
#
# The TTFs are not in git. `lato_fonts()` looks for Lato-Regular.ttf and
# Lato-Bold.ttf in
#   - the folder named by the environment variable LATO_DIR, if set (used as
#     is, never downloaded into), or else
#   - uncertainty_project/fonts/ (git-ignored cache), downloading them there
#     from the Google Fonts repository (SIL Open Font License) when missing.

using Downloads

const LATO_CACHE_DIR = joinpath(dirname(dirname(@__DIR__)), "fonts")
const LATO_URL = "https://github.com/google/fonts/raw/main/ofl/lato/"
const LATO_FILES = (regular = "Lato-Regular.ttf", bold = "Lato-Bold.ttf")

# TrueType files start with 0x00010000 (or "true"); anything else (an HTML
# error page, a truncated file) is rejected.
_lato_is_ttf(path) = isfile(path) && filesize(path) > 10_000 &&
    open(io -> read(io, 4), path) in (UInt8[0, 1, 0, 0], Vector{UInt8}("true"))

function _lato_download(dir)
    mkpath(dir)
    for file in LATO_FILES
        dest = joinpath(dir, file)
        _lato_is_ttf(dest) && continue
        url = LATO_URL * file
        @info "Downloading $file (Google Fonts, OFL) into $dir"
        tmp = dest * ".part"
        try
            Downloads.download(url, tmp)
            _lato_is_ttf(tmp) || error("downloaded file is not a TrueType font")
            mv(tmp, dest; force = true)
        catch err
            rm(tmp; force = true)
            error("Could not download $url: $(sprint(showerror, err)).\n" *
                  "Copy Lato-Regular.ttf and Lato-Bold.ttf (Google Fonts, OFL) into $dir, " *
                  "or set LATO_DIR to a folder holding them.")
        end
    end
end

"""
    lato_fonts() -> (; regular, bold)

Paths of the Lato TTFs, for `Theme(fonts = lato_fonts())`. Downloads them into
the git-ignored cache folder when needed; errors clearly if that fails.
"""
function lato_fonts()
    custom = get(ENV, "LATO_DIR", "")
    dir = isempty(custom) ? LATO_CACHE_DIR : custom
    paths = map(f -> joinpath(dir, f), LATO_FILES)
    all(_lato_is_ttf, paths) && return paths
    isempty(custom) || error("Lato-Regular.ttf / Lato-Bold.ttf not found in LATO_DIR = $custom.")
    _lato_download(dir)
    paths
end
