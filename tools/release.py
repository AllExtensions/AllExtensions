"""Releases a new version of AllExtensions or of one module: changelog, version, tag,
CurseForge upload, push.

    python3 tools/release.py minor
    python3 tools/release.py 1.1.0 --dry-run
    python3 tools/release.py 1.1.0 --module rxp

The core and each module are released on their own. Each repository has its own version,
its own CHANGELOG.md, its own tags and its own CurseForge project. Without --module the
script releases the core, this repository: the download holds the AllExtensions folder. With
--module it releases a module repository, cloned next to this one in a folder named
AllExtensions_<module>: the download holds the module's folder and the folders of its
integrations. Name the module by its ID (rxp) or by its folder (AllExtensions_RestedXP).

Branches of the core: develop is where work and pull requests land; main holds released
code only. A release runs from develop (or from a hotfix/* branch cut from main). A module
repository has only main: its release runs from main and is tagged there.

A release goes in two runs:

1. First run, no "## <version>" section in the repository's CHANGELOG.md yet: the script
   writes a draft section from the commit subjects since the last release and stops. Rewrite
   the draft for players (docs/WRITING.md) and delete its draft comment line. A module
   repository without a CHANGELOG.md gets the file in this run.
2. Second run: checks the branch, the remote and the token, sets "## Version:" in every TOC
   of the repository, runs tools/build.py (tests and zip), asks to go on, then commits
   "[🌱] release: <version>", moves main to it, tags v<version>, uploads the zip to
   CurseForge and pushes main, the branch and the tag to origin. The CurseForge changelog is
   the section without its "### For module authors" group; the tag keeps the whole section.

A beta or alpha version (1.2.0-beta.1) of the core is tagged on develop and main does not
move. A hotfix release is merged back into develop afterwards.

If the upload or the push fails, fix the cause and run the same command again: the script
finds its own tag, skips the steps already done and does not upload the file twice.

The CurseForge project comes from "## X-Curse-Project-ID:" in the TOC of the folder the
repository is named after. A module's TOC also names the CurseForge projects its download
goes with, by slug (the last part of a project's address on CurseForge):

    ## X-Curse-Required: <slug of AllExtensions>, <slug of the addon the module extends>
    ## X-Curse-Optional: <slugs of the addons its integrations connect>

CurseForge lists them on the file as required and optional dependencies. A module without
a required project is not uploaded: it does not run without the core.

The API token comes from the CF_API_TOKEN environment variable, or from a CF_API_TOKEN=...
line in the .env file next to the README. Create one at
https://authors.curseforge.com/#/settings/api-tokens.
"""
import argparse
import datetime
import json
import os
import re
import shlex
import shutil
import subprocess
import sys
import tempfile

import addons
import build

ROOT = addons.ROOT
CL_PATH = os.path.join(ROOT, "CHANGELOG.md")
CL_REL = "CHANGELOG.md"
# The TOCs this repository holds: the core's. A module keeps its own version, set in its own
# repository.
TOC_RELS = ["%s/%s.toc" % (name, name) for name in addons.addon_folders(ROOT)]
REMOTE = "origin"
SCRATCH = os.path.join(ROOT, "dist", "release")
CF_SITE = os.environ.get("AE_CURSEFORGE_SITE") or "https://wow.curseforge.com"  # override: tests only
DRAFT_MARK = "<!-- draft:"
AUTHORS_GROUP = "For module authors"  # left out of the CurseForge changelog
VERSION_LINE = re.compile(r"(?m)^## Version:[ \t]*\S+")
# The repository a run releases, where git runs: this one, or the module's with --module.
REPO = ROOT


def run_git(args, quiet=False):
    """Runs git in the repository that is released. Returns its exit code and the lines it
    printed."""
    done = subprocess.run(["git", "-C", REPO] + list(args), stdout=subprocess.PIPE,
                          stderr=subprocess.DEVNULL if quiet else None, encoding="utf-8")
    lines = done.stdout.split("\n")
    if lines[-1] == "":
        lines.pop()
    return done.returncode, lines


def git(*args):
    code, lines = run_git(args)
    if code != 0:
        where = "" if REPO == ROOT else " in " + os.path.basename(REPO)
        sys.exit("git %s failed%s (exit code %d)." % (" ".join(args), where, code))
    return lines


def git_ok(*args):
    return run_git(args, quiet=True)[0] == 0


def first(lines):
    return lines[0] if lines else ""


def step(text):
    print("==> " + text)


def read_text(path):
    with open(path, encoding="utf-8", newline="") as f:
        return f.read()


def write_text(path, text):
    with open(path, "w", encoding="utf-8", newline="") as f:
        f.write(text)


def version_key(name):
    return tuple(int(part) for part in name.split("."))


# --- module repositories --------------------------------------------------------------

def module_repo(wanted):
    """The module repository that --module names: by its folder, or by the module ID in the
    TOC of the folder it is named after."""
    known = []
    for repo in addons.addon_places()[1:]:
        folder = build.main_folder(repo)
        module = re.search(r"(?m)^## X-AllExtensions-Module:[ \t]*(\S+)",
                           read_text(os.path.join(repo, folder, folder + ".toc")))
        names = [folder] + ([module.group(1)] if module else [])
        if wanted.lower() in [name.lower() for name in names]:
            if not os.path.exists(os.path.join(repo, ".git")):
                sys.exit("%s is not a git repository. Clone the module repository there." % folder)
            return repo
        known.append(" or ".join(reversed(names)))
    sys.exit("No module '%s' next to this repository. There is: %s." % (wanted, ", ".join(known) or "none"))


# --- changelog ------------------------------------------------------------------------

def changelog_section(text, version):
    found = re.search(r"(?ms)^## " + re.escape(version) + r"[ \t]*\r?\n(.*?)(?=^## |\Z)", text)
    return found.group(1).strip() if found else None


def player_notes(notes):
    """A changelog section without its group for module authors: the text CurseForge shows."""
    kept = re.sub(r"(?ms)^### " + re.escape(AUTHORS_GROUP) + r"[ \t]*\r?\n.*?(?=^### |\Z)", "", notes)
    return re.sub(r"\n{3,}", "\n\n", kept).strip()


def changelog_draft(version, since):
    names = {"rxp": "RestedXP", "almanac": "Almanac", "qol": "Quality of Life", "itemtree": "ItemTree",
             "ui": "Window", "wording": "Wording"}
    internal = ("docs", "tests", "tools", "repo", "release", "ci")
    subjects = git("log", "--no-merges", "--reverse", "--format=%s", since + "..HEAD" if since else "HEAD")
    lines, left = [], []
    for subject in subjects:
        scoped = re.fullmatch(r"(?:\[[^\]]*\]\s*)?([a-z0-9-]+):\s*(.+)", subject)
        if not scoped:
            lines.append("- " + subject)
        elif scoped.group(1) in internal:
            left.append(subject)
        else:
            lines.append("- **%s.** %s" % (names.get(scoped.group(1), scoped.group(1)), scoped.group(2)))
    if not lines:
        lines = ["- (no player-facing commits found)"]
    out = ["## " + version, "", DRAFT_MARK + " rewrite for players (docs/WRITING.md), then delete this line -->"] + lines
    if left:
        out += ["", "<!-- left out as internal: %s -->" % "; ".join(left)]
    return "\n".join(out) + "\n"


# --- CurseForge: token, game version --------------------------------------------------

def curseforge_token():
    token = os.environ.get("CF_API_TOKEN") or os.environ.get("CF_API_KEY")
    local = os.path.join(ROOT, ".env")
    if not token and os.path.isfile(local):
        for line in read_text(local).splitlines():
            name, _, value = line.partition("=")
            if name.strip() == "CF_API_TOKEN":
                token = value.strip().strip("'\"")
    if not token:
        sys.exit("No CurseForge token: set CF_API_TOKEN, or add a CF_API_TOKEN=... line to .env.")
    return token


def curl(token, *args, cwd=None):
    """Runs curl with the token header. Returns the HTTP status and the response body. The
    header goes in through stdin, so the token does not show in the process list."""
    with tempfile.TemporaryDirectory() as folder:
        answer = os.path.join(folder, "answer")
        done = subprocess.run(["curl", "-sS", "-H", "@-", "-o", answer, "-w", "%{http_code}"] + list(args),
                              input="X-Api-Token: %s\n" % token, stdout=subprocess.PIPE, encoding="utf-8", cwd=cwd)
        if done.returncode != 0:
            sys.exit("curl failed (exit code %d)." % done.returncode)
        return done.stdout.strip(), read_text(answer) if os.path.exists(answer) else ""


def version_type_id(interface):
    for pattern, type_id in ((r"11\d{3}", 67408),   # Classic Era
                             (r"16\d{3}", 88568),   # Forever
                             (r"20\d{3}", 73246),   # Burning Crusade Classic
                             (r"30\d{3}", 73713),   # Wrath Classic
                             (r"40\d{3}", 77522),   # Cataclysm Classic
                             (r"50\d{3}", 79434),   # Mists Classic
                             (r"380\d{2}", 81212)):  # Titan
        if re.fullmatch(pattern, interface):
            return type_id
    return 517  # Retail


def is_below(name, want):
    try:
        return version_key(name) < version_key(want)
    except ValueError:
        return False


def find_game_versions(toc, token, chosen):
    """The CurseForge game versions to upload for: one for each interface number in the TOC."""
    step("Reading CurseForge game versions")
    status, body = curl(token, CF_SITE + "/api/game/wow/versions")
    if status != "200":
        sys.exit("CurseForge refused the version list request (HTTP %s; is the token right?): %s"
                 % (status, body.strip()[:300]))
    try:
        listed = json.loads(body)
    except ValueError:
        sys.exit("CurseForge did not answer the version list request with JSON: %s" % body.strip()[:300])

    line = re.search(r"(?m)^## Interface:\s*(.+?)\s*$", toc)
    interfaces = [i.strip() for i in line.group(1).split(",") if re.fullmatch(r"\d{5,6}", i.strip())] if line else []
    if not interfaces:
        sys.exit('No "## Interface:" line in the TOC.')

    found = []
    for interface in interfaces:
        type_id = version_type_id(interface)
        of_type = [v for v in listed if v.get("gameVersionTypeID") == type_id]
        want = chosen or "%d.%d.%d" % (int(interface[:-4]), int(interface[-4:-2]), int(interface[-2:]))
        match = next((v for v in of_type if v["name"] == want), None)
        if not match:
            if chosen:
                sys.exit("CurseForge has no game version '%s' for interface %s." % (chosen, interface))
            # Same fallback as the BigWigs packager: the newest version below, else the newest of the type.
            below = [v for v in of_type if is_below(v["name"], want)]
            match = max(below or of_type, key=lambda v: v["id"], default=None)
            if not match:
                sys.exit("CurseForge lists no game version of type %d for interface %s." % (type_id, interface))
            print("Warning: CurseForge has no game version %s; using %s. Pass --game-version to choose."
                  % (want, match["name"]), file=sys.stderr)
        if match["id"] not in [v["id"] for v in found]:
            found.append(match)
    return found


def relations(toc):
    """The CurseForge projects a download goes with, as the upload names them: the slugs
    after "## X-Curse-Required:" and "## X-Curse-Optional:" in the TOC."""
    found = []
    for field, kind in (("Required", "requiredDependency"), ("Optional", "optionalDependency")):
        line = re.search(r"(?m)^## X-Curse-%s:[ \t]*(.*?)[ \t]*$" % field, toc)
        for slug in line.group(1).split(",") if line else []:
            if slug.strip():
                found.append({"slug": slug.strip(), "type": kind})
    return found


# --- hotfix ---------------------------------------------------------------------------

def merge_hotfix_into_develop(version, notes, scratch):
    step("Merging the hotfix into develop")
    git("switch", "--quiet", "develop")
    if git_ok("rev-parse", "--verify", "--quiet", "refs/remotes/%s/develop" % REMOTE):
        git("merge", "--quiet", "--ff-only", REMOTE + "/develop")
    merge_file = os.path.join(scratch, "merge.txt")
    write_text(merge_file, "release: merge %s into develop\n" % version)
    if subprocess.run(["git", "-C", ROOT, "merge", "--no-ff", "-F", merge_file, "main"]).returncode != 0:
        # The version lines and the changelog differ on every hotfix; settle those here.
        conflicts = git("diff", "--name-only", "--diff-filter=U")
        for rel in [rel for rel in TOC_RELS if rel in conflicts]:
            # Three-way merge of the TOC with each side's version line set to develop's.
            develop_toc = "\n".join(git("show", ":2:" + rel))
            develop_version = re.search(r"(?m)^## Version:[ \t]*(\S+)", develop_toc).group(1)
            parts = {}
            for stage in (1, 2, 3):
                text = VERSION_LINE.sub("## Version: " + develop_version, "\n".join(git("show", ":%d:%s" % (stage, rel))))
                parts[stage] = os.path.join(scratch, "toc.%d" % stage)
                write_text(parts[stage], text + "\n")
            if subprocess.run(["git", "-C", ROOT, "merge-file", "-q", parts[2], parts[1], parts[3]]).returncode == 0:
                shutil.copyfile(parts[2], os.path.join(ROOT, rel))
                git("add", "--", rel)
        if CL_REL in conflicts:
            # develop's changelog with the hotfix section put in before the first older version.
            develop_changelog = "\n".join(git("show", ":2:" + CL_REL)) + "\n"
            section = "## %s\n\n%s\n\n" % (version, notes)
            at = next((older.start() for older in re.finditer(r"(?m)^## (\d+\.\d+\.\d+)", develop_changelog)
                       if version_key(older.group(1)) < version_key(version)), -1)
            if at >= 0:
                develop_changelog = develop_changelog[:at] + section + develop_changelog[at:]
            else:
                develop_changelog = develop_changelog.rstrip() + "\n\n" + section
            write_text(CL_PATH, develop_changelog)
            git("add", "--", CL_REL)
        left = git("diff", "--name-only", "--diff-filter=U")
        if left:
            sys.exit("The merge into develop has conflicts in %s. Main, the tag and the upload are done: "
                     "resolve these, commit and push develop." % ", ".join(left))
        git("commit", "--quiet", "-F", merge_file)
    git("push", REMOTE, "develop")


# --- GitHub release -------------------------------------------------------------------

def uploaded_zip(version, folder="AllExtensions"):
    """The copy of the zip that went to CurseForge. A later build writes the zip in dist/ again."""
    return os.path.join(SCRATCH, "%s-%s.zip" % (folder, version))


def github_release(version, notes, repo=None):
    """Creates the GitHub release of a version with the uploaded zip and the changelog section.
    The tag has to be on GitHub already. Without repo ("owner/name"), gh takes the repository
    of this clone. Returns whether the release was created."""
    os.makedirs(SCRATCH, exist_ok=True)
    notes_file = os.path.join(SCRATCH, "notes.md")
    write_text(notes_file, notes + "\n")
    command = ["gh", "release", "create", "v" + version, uploaded_zip(version), "--verify-tag",
               "--title", "AllExtensions " + version, "--notes-file", notes_file]
    if repo:
        command += ["--repo", repo]
    if "-" in version:
        command.append("--prerelease")
    try:
        created = subprocess.run(command, cwd=ROOT).returncode == 0
    except OSError:
        created = False
    if not created:
        print("Warning: gh release create failed; the CurseForge release and the tag are done. Run: "
              + shlex.join(command), file=sys.stderr)
    return created


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("version", help="the new version, such as 1.1.0 or 1.2.0-beta.1, or major, minor or patch "
                                        "to raise the last released version")
    parser.add_argument("--dry-run", action="store_true",
                        help="run every check and the build, then stop: commit, tag, upload and push nothing, "
                             "and put the core's TOC back")
    parser.add_argument("--yes", action="store_true", help="do not ask before committing and uploading")
    parser.add_argument("--github-release", action="store_true",
                        help="also create a GitHub release with the zip and the changelog section (needs gh); "
                             "for the core only")
    parser.add_argument("--game-version", metavar="NAME",
                        help="CurseForge game version name to upload for, such as 1.60.1; by default it is "
                             "worked out from \"## Interface:\" in the TOC")
    parser.add_argument("--module", metavar="NAME",
                        help="release this module in place of the core: its module ID, such as rxp, or the "
                             "folder of its repository, such as AllExtensions_RestedXP")
    args = parser.parse_args()
    if args.module and args.github_release:
        parser.error("--github-release works only for the core.")
    # The output of git and of the tests goes straight to the terminal: keep ours in order with it.
    sys.stdout.reconfigure(line_buffering=True)
    version = args.version

    # --- what is released: the core, or one module repository -------------------------

    repo = module_repo(args.module) if args.module else ROOT
    is_core = repo == ROOT
    folder = build.main_folder(repo)
    toc_path = os.path.join(repo, folder, folder + ".toc")
    toc_rels = ["%s/%s.toc" % (name, name) for name in addons.addon_folders(repo)]
    cl_path = os.path.join(repo, CL_REL)
    title = re.search(r"(?m)^## Title:[ \t]*(.+?)[ \t]*$", read_text(toc_path))
    title = title.group(1) if title else folder
    global REPO
    REPO = repo

    # --- branch and working tree ------------------------------------------------------

    branch = first(git("rev-parse", "--abbrev-ref", "HEAD"))
    is_hotfix = is_core and branch.startswith("hotfix/")
    if is_core and branch != "develop" and not is_hotfix:
        sys.exit("Release from develop or a hotfix/* branch, not '%s'." % branch)
    if not is_core and branch != "main":
        sys.exit("Release a module from main, not '%s'." % branch)

    # Only the files a release changes may be modified (the changelog and the TOCs); anything
    # else would end up in the zip without being in the commit.
    changed = [line[3:].strip('"') for line in git("status", "--porcelain", "--untracked-files=all")]
    dirty = [rel for rel in changed if rel not in toc_rels and rel != CL_REL]
    if dirty:
        sys.exit("Commit or stash these first: " + ", ".join(dirty))
    # ...and a TOC only in its version line.
    for rel in toc_rels:
        head_toc = "\n".join(git("show", "HEAD:" + rel))
        work_toc = read_text(os.path.join(repo, rel)).replace("\r", "")
        if VERSION_LINE.sub("", head_toc.rstrip()) != VERSION_LINE.sub("", work_toc.rstrip()):
            sys.exit("%s has changes besides its version line. Commit or stash them first." % rel)

    step("Fetching " + REMOTE)
    git("fetch", REMOTE, "--tags", "--prune", "--quiet")

    # A new clone has no main of its own: there is nothing of it to be behind.
    for name in dict.fromkeys((branch, "main")):
        if (git_ok("rev-parse", "--verify", "--quiet", "refs/heads/" + name)
                and git_ok("rev-parse", "--verify", "--quiet", "refs/remotes/%s/%s" % (REMOTE, name))):
            behind = int(first(git("rev-list", "--count", "%s..%s/%s" % (name, REMOTE, name))))
            if behind > 0:
                sys.exit("%s is %d commit(s) behind %s/%s. Pull first." % (name, behind, REMOTE, name))

    # --- version ----------------------------------------------------------------------

    # A released version has its tag on the remote. A tag that is only here belongs to a
    # release this script started and did not finish: "minor" must not count from it.
    released = set(ref.split("refs/tags/", 1)[1] for ref in git("ls-remote", "--tags", "--refs", REMOTE))
    tags = [t for t in git("tag", "--list", "v*", "--sort=-v:refname") if t in released]
    stable_tags = [t for t in tags if re.fullmatch(r"v\d+\.\d+\.\d+", t)]
    last_stable = stable_tags[0] if stable_tags else None

    if version in ("major", "minor", "patch"):
        if not last_stable:
            sys.exit("No v<x.y.z> tag yet, so '%s' has nothing to raise. Give the version." % version)
        major, minor, patch = version_key(last_stable[1:])
        version = {"major": "%d.0.0" % (major + 1),
                   "minor": "%d.%d.0" % (major, minor + 1),
                   "patch": "%d.%d.%d" % (major, minor, patch + 1)}[version]
    if not re.fullmatch(r"\d+\.\d+\.\d+(-(alpha|beta)(\.\d+)?)?", version):
        sys.exit("'%s' is not a version like 1.2.0 or 1.2.0-beta.1." % version)
    release_type = "alpha" if "-alpha" in version else "beta" if "-beta" in version else "release"
    is_stable = release_type == "release"
    if is_hotfix and not is_stable:
        sys.exit("A hotfix release must be a full release, not a beta or alpha.")

    # A full release moves main to this commit by fast-forward, here and on the remote.
    if is_stable:
        for ref in ("refs/heads/main", "refs/remotes/%s/main" % REMOTE):
            if git_ok("rev-parse", "--verify", "--quiet", ref) and not git_ok("merge-base", "--is-ancestor", ref, "HEAD"):
                sys.exit("main has commits that %s lacks. Merge main into %s first." % (branch, branch))

    tag = "v" + version
    if tag in released:
        sys.exit("%s is already on %s." % (tag, REMOTE))

    resume = False
    if git_ok("rev-parse", "--verify", "--quiet", "refs/tags/" + tag):
        if first(git("rev-parse", tag + "^{commit}")) != first(git("rev-parse", "HEAD")):
            sys.exit("A local tag %s exists but does not point at HEAD. Delete it or check out its commit." % tag)
        resume = True
        step("%s exists locally and is not on %s yet: finishing that release" % (tag, REMOTE))

    # Stable notes cover everything since the last stable release; a beta, since the last tag of any kind.
    since = last_stable if is_stable else (tags[0] if tags else None)

    # --- changelog --------------------------------------------------------------------

    # A module repository that was never released has no CHANGELOG.md yet.
    changelog = read_text(cl_path) if is_core or os.path.isfile(cl_path) else "# Changelog\n"
    notes = changelog_section(changelog, version)
    if notes is None:
        draft = changelog_draft(version, since)
        step("CHANGELOG.md has no '## %s' section. Draft from the commits since %s:" % (version, since or "the start"))
        print()
        print(draft)
        if args.dry_run:
            print("Dry run: CHANGELOG.md was not changed.")
            return
        heading = re.search(r"(?m)^## ", changelog)
        if heading:
            changelog = changelog[:heading.start()] + draft + "\n" + changelog[heading.start():]
        else:
            changelog = changelog.rstrip() + "\n\n" + draft
        write_text(cl_path, changelog)
        print("Written to %s. Rewrite it for players, delete the draft line, then run this command again."
              % os.path.relpath(cl_path, os.path.dirname(ROOT)))
        return
    if DRAFT_MARK in notes:
        sys.exit("The '## %s' section in CHANGELOG.md is still a draft. Rewrite it and delete the '%s' line."
                 % (version, DRAFT_MARK))
    if "<!--" in notes:
        sys.exit("The '## %s' section in CHANGELOG.md still has an HTML comment. Delete it; CurseForge would show it."
                 % version)
    in_repo = re.search(r"[\w/\\.-]+\.(?:md|lua|toc|py)\b|\]\((?!https?://)[^)]*\)", notes)
    if in_repo:
        sys.exit("The '## %s' section in CHANGELOG.md names '%s'. CurseForge shows the section: a file or a link "
                 "of the repository does not work there." % (version, in_repo.group(0)))
    upload_notes = player_notes(notes)
    if not upload_notes:
        sys.exit("The '## %s' section in CHANGELOG.md has only the '%s' group. CurseForge leaves it out: add "
                 "what players get." % (version, AUTHORS_GROUP))

    # --- CurseForge: project, token, game version -------------------------------------

    toc = read_text(toc_path)
    project = re.search(r"(?m)^## X-Curse-Project-ID:\s*(\d+)\s*$", toc)
    if not project:
        sys.exit("Add '## X-Curse-Project-ID: <id>' to %s.toc. The id is under About Project on the CurseForge page."
                 % folder)
    project_id = project.group(1)
    related = relations(toc)
    if not is_core and not [r for r in related if r["type"] == "requiredDependency"]:
        sys.exit("Add '## X-Curse-Required: <slug>' to %s.toc with the slug of AllExtensions on CurseForge: "
                 "a module does not run without the core." % folder)
    token = curseforge_token()
    game_versions = find_game_versions(toc, token, args.game_version)

    # --- build ------------------------------------------------------------------------

    # Every TOC of the repository gets the version. toc_before keeps what to put back if the
    # release stops.
    toc_before = {}
    for rel in toc_rels:
        path = os.path.join(repo, rel)
        old = read_text(path)
        new = VERSION_LINE.sub("## Version: " + version, old)
        if new != old:
            if resume:
                sys.exit("The version in %s is not %s, but %s already exists. Check out the tagged commit."
                         % (rel, version, tag))
            write_text(path, new)
            toc_before[path] = old

    def restore_tocs():
        for path, old in toc_before.items():
            write_text(path, old)

    step("Building (tests and zip)")
    try:
        zip_path = build.build(repo)
    except BaseException:
        restore_tocs()
        raise

    # --- summary ----------------------------------------------------------------------

    commit_count = len(git("log", "--no-merges", "--format=%h", since + "..HEAD" if since else "HEAD"))
    print()
    print("  Releasing     %s" % title)
    print("  Version       %s (%s)" % (version, release_type))
    print("  From branch   %s, %d commit(s) since %s" % (branch, commit_count, since or "the start"))
    print("  Tag           %s on %s" % (tag, "main" if is_stable else branch))
    print("  CurseForge    project %s, game version %s" % (project_id, ", ".join(v["name"] for v in game_versions)))
    for kind, label in (("requiredDependency", "Required"), ("optionalDependency", "Optional")):
        slugs = [r["slug"] for r in related if r["type"] == kind]
        if slugs:
            print("  %-13s %s" % (label, ", ".join(slugs)))
    print("  Zip           %s (%d KB)" % (zip_path, round(os.path.getsize(zip_path) / 1024)))
    if upload_notes != notes:
        print("  Changelog     without '%s' on CurseForge; the tag and CHANGELOG.md keep it" % AUTHORS_GROUP)
    print()
    print(upload_notes)
    print()

    if args.dry_run:
        restore_tocs()
        print("Dry run: nothing was committed, tagged, uploaded or pushed.")
        return

    if not args.yes:
        try:
            answer = input("Commit, tag, upload to CurseForge and push? [y/N] ")
        except (EOFError, KeyboardInterrupt):
            answer = ""
        if answer.strip().lower() not in ("y", "yes"):
            restore_tocs()
            print("Stopped. The TOC is back as it was; CHANGELOG.md keeps your section.")
            sys.exit(1)

    os.makedirs(SCRATCH, exist_ok=True)

    # --- commit, main, tag ------------------------------------------------------------

    if not resume:
        git("add", "--", *toc_rels, CL_REL)
        if not git_ok("diff", "--cached", "--quiet"):
            message_file = os.path.join(SCRATCH, "commit.txt")
            write_text(message_file, "[🌱] release: %s\n" % version)
            step("Committing '[🌱] release: %s' on %s" % (version, branch))
            git("commit", "--quiet", "-F", message_file)
        # A module is released from main itself.
        if is_stable and branch != "main":
            step("Moving main to " + branch)
            # Fast-forward only: main has nothing that develop or the hotfix branch lacks.
            git("fetch", "--quiet", ".", "HEAD:main")
        tag_file = os.path.join(SCRATCH, "tag.txt")
        write_text(tag_file, "%s %s\n\n%s\n" % (title, version, notes))
        step("Tagging " + tag)
        git("tag", "-a", tag, "--cleanup=verbatim", "-F", tag_file, "HEAD")

    # --- upload -----------------------------------------------------------------------

    record = os.path.join(ROOT, "dist", "%s-%s.curseforge.json" % (folder, version))
    if os.path.exists(record):
        step("Already uploaded to CurseForge (see %s), skipping the upload" % record)
    else:
        metadata = {
            "displayName": "%s %s" % (title, version),
            "changelog": upload_notes,
            "changelogType": "markdown",
            "gameVersions": [int(v["id"]) for v in game_versions],
            "releaseType": release_type,
        }
        if related:
            metadata["relations"] = {"projects": related}
        write_text(os.path.join(SCRATCH, "metadata.json"), json.dumps(metadata, indent=2))
        step("Uploading to CurseForge project " + project_id)
        # Run from dist/ with names of our own: curl reads ";" and "," in a form value as options.
        status, body = curl(token, "--retry", "3", "--retry-delay", "10",
                            "-F", "metadata=<release/metadata.json", "-F", "file=@" + os.path.basename(zip_path),
                            "%s/api/projects/%s/upload-file" % (CF_SITE, project_id),
                            cwd=os.path.join(ROOT, "dist"))
        if status != "200":
            sys.exit("CurseForge upload failed (HTTP %s): %s\nNothing was pushed. Fix the cause and run the same "
                     "command again." % (status, body))
        file_id = json.loads(body)["id"]
        shutil.copyfile(zip_path, uploaded_zip(version, folder))
        write_text(record, json.dumps({"version": version, "projectId": project_id, "fileId": file_id,
                                       "uploaded": datetime.datetime.now().astimezone().isoformat()}, indent=2) + "\n")
        print("  CurseForge file %s (processing takes a few minutes before it is public)" % file_id)

    # --- push -------------------------------------------------------------------------

    refs = list(dict.fromkeys((["main"] if is_stable else []) + [branch, tag]))
    step("Pushing %s to %s" % (", ".join(refs), REMOTE))
    git("push", "--atomic", REMOTE, *refs)

    if is_hotfix:
        merge_hotfix_into_develop(version, notes, SCRATCH)

    if args.github_release:
        step("Creating the GitHub release " + tag)
        github_release(version, notes)

    print()
    print("%s %s released." % (title, version))


if __name__ == "__main__":
    main()
