"""Checks module repositories for the catalog and writes the catalog's Lua data file.

    python3 tools/catalog.py check <modules.txt> [--base <old modules.txt>] [--local]
    python3 tools/catalog.py write [--list <modules.txt>] [--out <file>] [--local]

The catalog is a text file, modules.txt: one repository address per line,
https://github.com/<owner>/<repository>. Empty lines and lines that start with # are skipped.
Every field of an entry comes from the TOC files in the repository.

check reads each line (with --base, only the lines that are not in the old list), prints a
report in Markdown and exits with 1 when a line fails. The rules are the ones the core applies
to a TOC (AllExtensions/Core/Units.lua) and the catalog's own. write checks every line and
writes the lines that pass into a Lua file the core loads. A line that fails is reported and
left out. When the list is missing, an existing data file stays as it is.

A repository is read through a source: the paths in it and the content of one file. The sources
are a local folder and the zip that GitHub builds for the repository
(https://github.com/<owner>/<repository>/archive/HEAD.zip). The zip comes from outside and is
never unpacked to disk: the names and the TOC files are read in memory, the size of the
download and of a TOC are limited, and nothing in it runs. No credential is sent.

--local reads a repository from the folder of that name next to this repository when there
is one (AllExtensions_<module>), and downloads the others.

Nothing calls write() by itself. Run "python3 tools/catalog.py write" before a release of the
core, read the diff of AllExtensions/Core/CatalogData.lua and commit it on its own. The list is
read from ../AllExtensions_Catalog/modules.txt. Without the list the data file stays as it is.
tools/build.py only prints the date and the number of modules of the data file it packs.
"""
import argparse
import datetime
import io
import os
import re
import stat
import sys
import urllib.error
import urllib.request
import zipfile

import addons

ROOT = addons.ROOT
LIST = os.path.join(os.path.dirname(ROOT), "AllExtensions_Catalog", "modules.txt")
OUT = os.path.join(ROOT, "AllExtensions", "Core", "CatalogData.lua")
FORMAT = 1
WRITTEN, NO_LIST, UNREAD = "written", "no list", "unread"

MAX_ZIP = 50 * 1024 * 1024
MAX_TOC = 64 * 1024
MAX_FILES = 20000
MAX_VALUE = 1000
ICON_EXTENSIONS = (".blp", ".tga", ".jpg", ".jpeg", ".png")
ICON_GUESSED = (".blp", ".tga", ".jpg", ".jpeg")
ADDRESS = re.compile(r"https://github\.com/([A-Za-z0-9_.-]+)/([A-Za-z0-9_.-]+)")
FILE_LINK = re.compile(r"/(blob|raw|releases/download|archive)/|\.zip$", re.IGNORECASE)
ID = re.compile(r"[a-z][a-z0-9-]*")
USER_AGENT = "allextensions-catalog-check"

# The wording of every message. %s are filled in by the rules below.
MESSAGES = {
    "address": "Use a GitHub repository address in the form https://github.com/<owner>/<repository>.",
    "file_link": "This address points to a file. Use the repository address.",
    "fetch": "Could not read the repository (%s).",
    "no_unit": "No module or integration was found in the repository. Each module or integration TOC needs X-AllExtensions-Module.",
    "id_form": "%s: the %s id %s must start with a lowercase letter and contain only lowercase letters, digits, or hyphens.",
    "id_reserved": "%s: the module id %s is reserved for /ae. Choose another id.",
    "api_missing": "%s: X-AllExtensions-API must be a whole number.",
    "api_new": "%s: X-AllExtensions-API is %s. The highest API version AllExtensions supports is %s.",
    "lod": "%s: the TOC needs LoadOnDemand: 1.",
    "icon_missing": "%s: the module TOC needs IconTexture.",
    "icon_form": "%s: IconTexture must point to a game icon (Interface\\Icons\\<name>) or a .blp, .tga, .jpg, .jpeg, or .png file under Interface\\AddOns\\%s\\. Only .png files need the extension in the path.",
    "icon_other": "%s: IconTexture points outside the addon folder. Choose a file under Interface\\AddOns\\%s\\.",
    "icon_file": "%s: the IconTexture file %s is missing from the repository.",
    "integration_addon": "%s: the integration TOC needs X-AllExtensions-Addon.",
    "job": "%s: X-AllExtensions-Uses lists an unsupported job (%s).",
    "curse": "%s: X-Curse-Project-ID must be a number.",
    "long": "%s: the value of %s is over the %d-character limit.",
    "twice": "Folders %s and %s both use the %s id %s.",
    "zip_big": "The download exceeds the %d MB limit.",
    "zip_bad": "The download is not a valid zip file.",
    "zip_path": "The zip contains a path that leaves its folder.",
    "zip_many": "The zip contains more than %d files.",
    "toc_big": "%s: the TOC exceeds the %d KB limit.",
    "note_taken": "Module id %s is also listed by %s. The maintainer decides which entry to use at merge time.",
    "note_twice": "The list already contains this repository address.",
    "note_parent": "Module %s is missing from the list. Integration %s belongs to it.",
    "unread": "Could not read the repository (%s).",
    "unread_heading": "The check could not read these repositories.",
    "unread_again": "Run the check again.",
    "write_skipped": "The check could not read %d of the listed repositories. The data file was not updated.",
}


class RepositoryError(Exception):
    pass


class NetworkError(RepositoryError):
    """The repository could not be read for a reason that is not its own."""


def say(key, *args):
    return MESSAGES[key] % args


def quote(text, limit=80):
    """Text from a repository, safe inside a Markdown line."""
    text = re.sub(r"[`\r\n\t|<>\[\]]", " ", str(text))
    text = "".join(c for c in text if c.isprintable())
    return "`%s`" % (text if len(text) <= limit else text[:limit] + "...")


# --- reading a repository -------------------------------------------------------------------

class FolderSource:
    def __init__(self, folder):
        self.folder = folder

    def paths(self):
        found = []
        for here, folders, files in os.walk(self.folder):
            folders[:] = sorted(f for f in folders if f != ".git")
            for name in sorted(files):
                path = os.path.join(here, name)
                if os.path.isfile(path) and not os.path.islink(path):
                    found.append(os.path.relpath(path, self.folder).replace(os.sep, "/"))
        return found

    def read(self, path, limit=MAX_TOC):
        with open(os.path.join(self.folder, path), "rb") as f:
            data = f.read(limit + 1)
        if len(data) > limit:
            raise RepositoryError("too large")
        return data


class ZipSource:
    def __init__(self, data):
        try:
            self.zip = zipfile.ZipFile(io.BytesIO(data))
            infos = self.zip.infolist()
        except zipfile.BadZipFile:
            raise RepositoryError(say("zip_bad"))
        if len(infos) > MAX_FILES:
            raise RepositoryError(say("zip_many", MAX_FILES))
        self.names = {}
        top = None
        for info in infos:
            name = info.filename
            parts = name.split("/")
            if (name.startswith("/") or "\\" in name or "\0" in name
                    or any(part in ("..", ".") or ":" in part for part in parts[:-1] + [parts[-1] or "x"])):
                raise RepositoryError(say("zip_path"))
            if top is None:
                top = parts[0]
            elif parts[0] != top:
                raise RepositoryError(say("zip_bad"))
            if info.is_dir() or len(parts) < 2 or stat.S_ISLNK(info.external_attr >> 16):
                continue
            self.names["/".join(parts[1:])] = info

    def paths(self):
        return sorted(self.names)

    def read(self, path, limit=MAX_TOC):
        with self.zip.open(self.names[path]) as f:
            data = f.read(limit + 1)
        if len(data) > limit:
            raise RepositoryError("too large")
        return data


class SameHostRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        if not re.match(r"https://(github\.com|codeload\.github\.com)/", newurl):
            raise urllib.error.URLError("redirect to another address")
        return super().redirect_request(req, fp, code, msg, headers, newurl)


def download(owner, repository):
    url = "https://github.com/%s/%s/archive/HEAD.zip" % (owner, repository)
    request = urllib.request.Request(url, headers={"User-Agent": USER_AGENT})
    opener = urllib.request.build_opener(SameHostRedirect)
    try:
        with opener.open(request, timeout=30) as answer:
            if int(answer.headers.get("Content-Length") or 0) > MAX_ZIP:
                raise RepositoryError(say("zip_big", MAX_ZIP // 1024 // 1024))
            data = answer.read(MAX_ZIP + 1)
    except urllib.error.HTTPError as error:
        if error.code >= 500 or error.code == 429:
            raise NetworkError(say("unread", "GitHub answered %d" % error.code))
        raise RepositoryError(say("fetch", "GitHub answered %d" % error.code))
    except (urllib.error.URLError, OSError):
        raise NetworkError(say("unread", "no answer from GitHub"))
    if len(data) > MAX_ZIP:
        raise RepositoryError(say("zip_big", MAX_ZIP // 1024 // 1024))
    return data


def open_repository(address, local=False):
    """The source of the repository at an address. Raises RepositoryError."""
    match = ADDRESS.fullmatch(address)
    if not match:
        raise RepositoryError(say("fetch", "the address is not valid"))
    owner, repository = match.groups()
    folder = os.path.join(os.path.dirname(ROOT), repository)
    if local and os.path.isdir(folder) and os.sep not in repository:
        return FolderSource(folder)
    return ZipSource(download(owner, repository))


# --- what the core knows --------------------------------------------------------------------

def core_api():
    with open(os.path.join(ROOT, "AllExtensions", "Core", "Core.lua"), encoding="utf-8") as f:
        return int(re.search(r"AE\.API_VERSION\s*=\s*(\d+)", f.read()).group(1))


def core_reserved():
    with open(os.path.join(ROOT, "AllExtensions", "Core", "Units.lua"), encoding="utf-8") as f:
        return set(re.findall(r"(\w+) = 1", re.search(r"local RESERVED = \{(.*?)\}", f.read()).group(1)))


def core_jobs():
    folder = os.path.join(ROOT, "AllExtensions", "Core", "Jobs")
    names = set()
    for name in sorted(os.listdir(folder)):
        with open(os.path.join(folder, name), encoding="utf-8") as f:
            names.update(re.findall(r'Jobs\.Define\("([^"]+)"', f.read()))
    return names


# --- the check ------------------------------------------------------------------------------

class Result:
    def __init__(self, address):
        self.address = address
        self.problems, self.notes, self.units = [], [], []
        self.unread = None

    @property
    def passed(self):
        return not self.problems and not self.unread


def parse_toc(data):
    fields = {}
    for line in data.decode("utf-8-sig", errors="replace").splitlines():
        match = re.match(r"##\s*([^:\s][^:]*?)\s*:\s*(.*?)\s*$", line)
        if match and match.group(1) not in fields:
            fields[match.group(1)] = match.group(2)
    return fields


def addon_folders(paths):
    have = set(paths)
    return sorted({p.split("/")[0] for p in paths if "/" in p and "%s/%s.toc" % (p.split("/")[0], p.split("/")[0]) in have})


def has_icon_file(paths, folder, rest):
    wanted = [(folder + "/" + rest.replace("\\", "/")).lower()]
    if not rest.lower().endswith(ICON_EXTENSIONS):
        wanted = [wanted[0] + ext for ext in ICON_GUESSED]
    return any(path.lower() in wanted for path in paths)


def check_icon(unit, paths, problems):
    folder, value = unit["folder"], unit["icon"]
    parts = value.replace("/", "\\").split("\\")
    clean = all(part not in ("", ".", "..") for part in parts[2:])
    head = [part.lower() for part in parts[:2]]
    if head[0] == "interface" and head[1:] == ["icons"] and len(parts) > 2 and clean:
        return
    if head[0] == "interface" and head[1:] == ["addons"] and len(parts) > 3 and clean:
        if parts[2].lower() != folder.lower():
            problems.append(say("icon_other", folder, folder))
        elif not has_icon_file(paths, folder, "\\".join(parts[3:])):
            problems.append(say("icon_file", folder, quote(value)))
        return
    problems.append(say("icon_form", folder, folder))


def read_unit(folder, source, paths, api, jobs, problems):
    """The fields of one addon folder, or None when it is not a module or an integration."""
    try:
        fields = parse_toc(source.read(folder + "/" + folder + ".toc"))
    except RepositoryError:
        problems.append(say("toc_big", folder, MAX_TOC // 1024))
        return None
    module_id = fields.get("X-AllExtensions-Module")
    if not module_id:
        return None
    integration = fields.get("X-AllExtensions-Integration")
    kind = "integration" if integration else "module"
    unit = {
        "folder": folder, "kind": kind, "id": integration or module_id, "module": module_id,
        "name": fields.get("X-AllExtensions-Name") or fields.get("Title"), "notes": fields.get("Notes"),
        "author": fields.get("Author"), "version": fields.get("Version"), "icon": fields.get("IconTexture"),
        "addon": fields.get("X-AllExtensions-Addon"), "addonTitle": fields.get("X-AllExtensions-AddonTitle"),
        "curse": fields.get("X-Curse-Project-ID"),
    }
    for key, value in fields.items():
        if len(value) > MAX_VALUE:
            problems.append(say("long", folder, quote(key), MAX_VALUE))
            return None
    for what, value in (("module", module_id), ("integration", integration)):
        if value and not ID.fullmatch(value):
            problems.append(say("id_form", folder, what, quote(value)))
    if module_id in core_reserved():
        problems.append(say("id_reserved", folder, module_id))
    api_value = fields.get("X-AllExtensions-API", "")
    if not re.fullmatch(r"[0-9]+", api_value) or int(api_value) < 1:
        problems.append(say("api_missing", folder))
    elif int(api_value) > api:
        problems.append(say("api_new", folder, api_value, api))
    if fields.get("LoadOnDemand") != "1":
        problems.append(say("lod", folder))
    for job in [j.strip() for j in re.split(r"[,;]", fields.get("X-AllExtensions-Uses", "")) if j.strip()]:
        if job not in jobs:
            problems.append(say("job", folder, quote(job)))
    if kind == "module" and not unit["icon"]:
        problems.append(say("icon_missing", folder))
    elif unit["icon"]:
        check_icon(unit, paths, problems)
    if kind == "integration" and not unit["addon"]:
        problems.append(say("integration_addon", folder))
    if unit["curse"] is not None and not re.fullmatch(r"[0-9]+", unit["curse"]):
        problems.append(say("curse", folder))
    return unit


def check(address, source):
    """Checks one repository. Returns a Result: problems, notes and the units it holds."""
    result = Result(address)
    api, jobs = core_api(), core_jobs()
    paths = source.paths()
    for folder in addon_folders(paths):
        unit = read_unit(folder, source, paths, api, jobs, result.problems)
        if unit:
            result.units.append(unit)
    if not result.units and not result.problems:
        result.problems.append(say("no_unit"))
    seen = {}
    for unit in result.units:
        key = (unit["kind"], unit["module"], unit["id"])
        if key in seen:
            result.problems.append(say("twice", seen[key], unit["folder"], unit["kind"], quote(unit["id"])))
        seen[key] = unit["folder"]
    return result


def check_address(address, local=False):
    result = Result(address)
    if FILE_LINK.search(address):
        result.problems.append(say("file_link"))
        return result
    if not ADDRESS.fullmatch(address):
        result.problems.append(say("address"))
        return result
    try:
        return check(address, open_repository(address, local))
    except NetworkError as error:
        result.unread = str(error)
        return result
    except RepositoryError as error:
        result.problems.append(str(error))
        return result


# --- the list -------------------------------------------------------------------------------

def read_list(path):
    """The addresses of a list, in order."""
    with open(path, encoding="utf-8-sig") as f:
        lines = [line.strip() for line in f]
    return [line for line in lines if line and not line.startswith("#")]


def evaluate(addresses, local=False):
    """A Result for each address. Adds the notes that depend on the whole list."""
    results, offered, seen = [], {}, set()
    for address in addresses:
        result = check_address(address, local)
        if address in seen:
            result.notes.append(say("note_twice"))
        seen.add(address)
        results.append(result)
        if result.passed:
            for unit in result.units:
                if unit["kind"] == "module":
                    if unit["id"] in offered and offered[unit["id"]] != address:
                        result.notes.append(say("note_taken", quote(unit["id"]), quote(offered[unit["id"]], 120)))
                    offered.setdefault(unit["id"], address)
    for result in results:
        if result.passed:
            for unit in result.units:
                if unit["kind"] == "integration" and unit["module"] not in offered:
                    result.notes.append(say("note_parent", quote(unit["module"]), quote(unit["id"])))
    return results


def link(address, unit, units=()):
    """Where a player gets an addon folder: its own CurseForge project, else the one project
    the folders of its repository name (an integration ships in its module's download), else
    the repository."""
    named = {other["curse"] for other in units if other["curse"]}
    project = unit["curse"] or (named.pop() if len(named) == 1 else None)
    if project and project.isdigit():
        return "https://www.curseforge.com/projects/" + project
    return address


def entries(results):
    """The modules of the lines that passed, one entry for each module id."""
    modules = {}
    for result in results:
        if not result.passed:
            continue
        for unit in result.units:
            if unit["kind"] != "module":
                continue
            where = link(result.address, unit, result.units)
            if unit["id"] not in modules:
                icon = unit["icon"]
                modules[unit["id"]] = {
                    "id": unit["id"], "folder": unit["folder"], "name": unit["name"] or unit["id"],
                    "icon": icon if icon and icon.replace("/", "\\").lower().startswith("interface\\icons\\") else None,
                    "desc": unit["notes"], "author": unit["author"], "version": unit["version"],
                    "addon": unit["addon"], "addonTitle": unit["addonTitle"], "link": where,
                    "integrations": [], "sources": [],
                }
            else:
                modules[unit["id"]]["sources"].append(
                    {"folder": unit["folder"], "author": unit["author"], "link": where})
    for result in results:
        if not result.passed:
            continue
        for unit in result.units:
            if unit["kind"] == "integration" and unit["module"] in modules:
                modules[unit["module"]]["integrations"].append({
                    "id": unit["id"], "name": unit["name"] or unit["id"], "folder": unit["folder"],
                    "author": unit["author"], "addon": unit["addon"], "addonTitle": unit["addonTitle"],
                    "link": link(result.address, unit, result.units)})
    for entry in modules.values():
        more = []
        for part in [entry] + entry["sources"] + entry["integrations"]:
            more += [part.get("name"), part.get("desc"), part.get("author"), part.get("addonTitle"), part.get("addon")]
        entry["more"] = [text for text in dict.fromkeys(more) if text and text not in (entry["name"], entry["desc"], entry["author"])]
    return list(modules.values())


# --- the data file --------------------------------------------------------------------------

def lua_string(text):
    out = ['"']
    for char in text:
        if char in '"\\':
            out.append("\\" + char)
        elif char == "\n":
            out.append("\\n")
        elif ord(char) < 32 or ord(char) == 127:
            out.append("\\%03d" % ord(char))
        else:
            out.append(char)
    out.append('"')
    return "".join(out)


def lua_value(value, depth):
    pad, inner = "    " * depth, "    " * (depth + 1)
    if isinstance(value, bool):
        return "true" if value else "false"
    if isinstance(value, int):
        return str(value)
    if isinstance(value, str):
        return lua_string(value)
    if isinstance(value, list):
        if not value:
            return "{}"
        return "{\n" + "".join(inner + lua_value(v, depth + 1) + ",\n" for v in value) + pad + "}"
    return "{\n" + "".join("%s%s = %s,\n" % (inner, k, lua_value(v, depth + 1))
                           for k, v in value.items() if v is not None) + pad + "}"


def data_file(results, date):
    data = {"format": FORMAT, "date": date, "modules": entries(results)}
    return ("-- The modules of the catalog, installed or not. Written by tools/catalog.py.\n"
            "local _, AE = ...\n\nAE.Catalog = %s\n" % lua_value(data, 0))


def data_summary(path=OUT):
    """The date and the number of modules of a data file, as (date, count)."""
    with open(path, encoding="utf-8") as f:
        text = f.read()
    date = re.search(r'(?m)^    date = "([^"\n]*)",$', text)
    return (date.group(1) if date else None), len(re.findall(r"(?m)^            id = ", text))


def write(list_path=LIST,out=OUT, local=False, date=None):
    """Checks the list and writes the data file from the lines that pass. Returns WRITTEN, or
    NO_LIST or UNREAD when the data file stays as it is: the list is missing, or a line could
    not be read because of the network."""
    if not os.path.isfile(list_path):
        print("There is no list at %s. The data file stays as it is." % list_path)
        return NO_LIST
    results = evaluate(read_list(list_path), local)
    unread = [r for r in results if r.unread]
    if unread:
        for result in unread:
            print("%s: %s" % (result.address, result.unread), file=sys.stderr)
        print(say("write_skipped", len(unread)), file=sys.stderr)
        return UNREAD
    for result in results:
        for problem in result.problems:
            print("Left out %s: %s" % (result.address, problem), file=sys.stderr)
    text = data_file(results, date or datetime.date.today().isoformat())
    os.makedirs(os.path.dirname(os.path.abspath(out)), exist_ok=True)
    with open(out, "w", encoding="utf-8", newline="\n") as f:
        f.write(text)
    print("Wrote %s: %d modules from %d lines." % (out, len(entries(results)), len(results)))
    return WRITTEN


def report(results):
    failed = [r for r in results if r.problems]
    unread = [r for r in results if r.unread]
    lines = ["## Catalog check", "",
             "%d lines checked: %d passed, %d failed." % (len(results), len(results) - len(failed) - len(unread), len(failed)), ""]
    if unread:
        lines += ["### " + say("unread_heading"), ""]
        lines += ["- %s: %s" % (quote(r.address, 120), r.unread) for r in unread]
        lines += ["", say("unread_again"), ""]
    for result in results:
        if result.unread:
            continue
        lines.append("### %s %s" % ("Passed:" if result.passed else "Failed:", quote(result.address, 120)))
        lines += ["- %s" % p for p in result.problems]
        lines += ["- Note: %s" % n for n in result.notes]
        if result.passed:
            for unit in result.units:
                lines.append("- %s %s (%s)" % (unit["kind"].capitalize(), quote(unit["id"]), quote(unit["folder"])))
        lines.append("")
    return "\n".join(lines)


def main():
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    commands = parser.add_subparsers(dest="command", required=True)
    one = commands.add_parser("check", help="check the lines of a list")
    one.add_argument("list")
    one.add_argument("--base", help="the old list: only the lines that are not in it are reported")
    one.add_argument("--local", action="store_true")
    two = commands.add_parser("write", help="write the data file")
    two.add_argument("--list", default=LIST)
    two.add_argument("--out", default=OUT)
    two.add_argument("--local", action="store_true")
    args = parser.parse_args()
    if args.command == "write":
        sys.exit(1 if write(args.list, args.out, args.local) == UNREAD else 0)
    addresses = read_list(args.list)
    old = set(read_list(args.base)) if args.base else set()
    results = evaluate(addresses, args.local)
    shown = [r for at, r in enumerate(results) if addresses[at] not in old]
    print(report(shown))
    sys.exit(1 if any(r.problems for r in shown) else 2 if any(r.unread for r in shown) else 0)


if __name__ == "__main__":
    main()
