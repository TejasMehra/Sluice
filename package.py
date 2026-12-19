"""Build a relocatable, ad hoc signed local alpha for the build Mac's architecture."""
import pathlib as p
import shutil
import subprocess as sp

root = p.Path(__file__).resolve().parent
build = root / "build"
app = build / "alpha" / "Sluice.app"
contents = app / "Contents"
frameworks = contents / "Frameworks"
licenses = contents / "Resources" / "Notices"
seen = {}
notices = {"postgresql@17": "COPYRIGHT", "openssl@4": "LICENSE.txt",
           "openssl@3": "LICENSE.txt", "krb5": "NOTICE", "gettext": "COPYING"}

def run(*args):
    sp.run(args, check=True, cwd=root)

def dependencies(path):
    lines = sp.check_output(["otool", "-L", path], text=True).splitlines()
    for line in lines[2 if path.suffix == ".dylib" else 1:]:
        name = line.strip().split(" (compatibility version")[0]
        if not name.startswith(("/usr/lib/", "/System/Library/")):
            yield name

def bundle(path):
    flags = []
    if path.suffix == ".dylib":
        flags.extend(["-id", "@loader_path/" + path.name])
    for lib in dependencies(path):
        src = p.Path(lib)
        if not src.is_absolute() or "Cellar" not in src.resolve().parts:
            raise RuntimeError(f"Review unresolved dependency {src}")
        target = frameworks / src.name
        if target not in seen:
            real = src.resolve()
            formula = real.parts[real.parts.index("Cellar")+1]
            prefix = next(a for a in real.parents if a.parent.name == formula)
            shutil.copy2(prefix / notices[formula], licenses / (formula + ".txt"))
            shutil.copyfile(real, target)
            seen[target] = real
            bundle(target)
        elif seen[target] != src.resolve():
            raise RuntimeError(f"Library name collision {src}")
        prefix = "@loader_path/" if path.suffix == ".dylib" else "@executable_path/../Frameworks/"
        flags.extend(["-change", lib, prefix + src.name])
    run("install_name_tool", *flags, path)
    for dep in dependencies(path):
        if not dep.startswith(("@loader_path/", "@executable_path/../Frameworks/")):
            raise RuntimeError(f"Unbundled dependency {dep}")

if __name__ == "__main__":
    run("bash", "build.sh")
    if app.exists():
        shutil.rmtree(app)
    shutil.copytree(build / "Sluice.app", app)
    frameworks.mkdir()
    licenses.mkdir()
    bundle(contents / "MacOS" / "Sluice")
    for lib in seen:
        run("codesign", "--force", "-s", "-", lib)
    run("codesign", "--force", "-s", "-", app)
    run("codesign", "--verify", "--deep", "--strict", app)
    run("ditto", "-c", "-k", "--keepParent", app, build / "Sluice-alpha.zip")
    print(f"Local test archive built with {len(seen)} libraries")
    relocated = build / "relocated"
    if (relocated / "Sluice.app").exists():
        shutil.rmtree(relocated / "Sluice.app")
    run("ditto", "-x", "-k", build / "Sluice-alpha.zip", relocated)
    run("codesign", "--verify", "--deep", "--strict", relocated / "Sluice.app")
    run("bash", "demo.sh", "--check-archive")
