# The packages and the release

How the artifacts of the repository are published, how a release is made and
how it is rolled back.

## The packages

Every module is published to **GitHub Packages** of this repository:

| Artifact | Packaging | The consumer |
|---|---|---|
| `com.ultibiz:ultibiz-parent` | POM | the parent of a downstream module |
| `com.ultibiz:ultibiz-spi` | JAR | a plugin that uses the contracts |
| `com.ultibiz:ultibiz-core` | JAR | the domain, the repositories, the services |
| `com.ultibiz:ultibiz-web` | WAR | the application, deployed on Tomcat 11 |

Each artifact carries a `-sources.jar` with the sources.

The registry is `https://maven.pkg.github.com/umaruta4/ultibiz` and the version
of an artifact is the version of the POMs of the release (a tag `v1.0.0`
publishes the version `1.0.0`).

## The consumption

A project that depends on the artifacts needs two entries.

The repository, in the `pom.xml` of the consumer:

```xml
<repositories>
  <repository>
    <id>github</id>
    <url>https://maven.pkg.github.com/umaruta4/ultibiz</url>
  </repository>
</repositories>
```

The credentials, in `~/.m2/settings.xml`:

```xml
<settings>
  <servers>
    <server>
      <id>github</id>
      <username>the account of GitHub</username>
      <password>the token with the scope read:packages</password>
    </server>
  </servers>
</settings>
```

The dependency:

```xml
<dependency>
  <groupId>com.ultibiz</groupId>
  <artifactId>ultibiz-core</artifactId>
  <version>1.0.0</version>
</dependency>
```

GitHub Packages asks for the authentication even for a public package — a
token with the scope `read:packages` is enough.

## The publication

The workflow [`.github/workflows/packages.yml`](../.github/workflows/packages.yml)
runs on a tag `v*` (or manually, with the button *Run workflow*) and does, in
this order:

1. the i18n audit and the static quality audit;
2. the build with all the tests, against a MariaDB service container — the
   tenant integration test creates a real second database;
3. the publication of every module and of its sources with the token of the
   repository (`packages: write`);
4. the upload of the WAR and of its SHA-256 checksum;
5. the creation of the GitHub release with the WAR and the checksum attached.

The publication needs no secret in the repository: the token of the workflow
has the permissions `contents: write` and `packages: write` of the repository
itself.

### The command line of a release

```bash
# on a clean main, with the release gate green
bash tools/release-check.sh

# the tag: the version of the POMs and the tag have to be the same
git tag -a v1.0.0 -m "UltiBiz 1.0.0"
git push origin v1.0.0
```

The workflow publishes `1.0.0` and creates the release
`https://github.com/umaruta4/ultibiz/releases/tag/v1.0.0`.

### The publication from the machine of the operator

When the workflow cannot be used, the same artifacts are published with the
Maven of the deploy host and a token of the account of GitHub:

```bash
bash tools/release-packages.sh
```

The script reads the token from the file of the credentials of the host (mode
600, outside the repository) and never prints it. The environment variables
`GITHUB_ACTOR`, `GITHUB_TOKEN` and `ULTIBIZ_REPO` are honoured when they are
set, so the operator does not have to store the token in a file.

### A version is published only once

GitHub Packages refuses a second upload of the same version. When a release
has to be redone, the new version goes into a new tag (`v1.0.1`), never into
the tag that is already published.

## The rollback

A release is rolled back by returning to the previous artifact:

1. restore the backup of the WAR (`ROOT.war.bak`) in the deploy;
2. delete the exploded directory, restart the service;
3. read the health endpoint;
4. when the migrations of the new release were applied, restore the dump of the
   backup with `tools/restore.sh` — the migration history is validated by
   Flyway at the start and a mismatch stops the application.

**A glob never picks the artifact.** With two versions in `target/`,
`cp ultibiz-web-*.war ROOT.war` fails and the old application keeps running —
a deploy without `set -e` would not even report it. Always take the newest WAR
and check the version in its manifest afterwards:

```bash
WAR=$(ls -t ultibiz-web/target/ultibiz-web-*.war | head -1)
cp "$WAR" /opt/tomcat/webapps/ROOT.war
# after the restart:
unzip -p /opt/tomcat/webapps/ROOT.war META-INF/MANIFEST.MF | grep Implementation-Version
```

The full procedure is in [`docs/RUNBOOK.md`](RUNBOOK.md) and
[`tools/release-checklist.md`](../tools/release-checklist.md).
