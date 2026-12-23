# Migrations

An upgrade starts from the last release, here the newest `v100.*` tag, not from the previous development build. Before
writing a legacy reader, a data move, or a test for one, check that the state it reads shipped:
`git tag --contains <commit>` on the commit that introduced it, or `git show <tag>:<path>` for the file as the release
had it. A state that only ever existed between two releases gets no migration; a development install holding it may lose
that setting or fall back to its default.

A release that resets or rewrites settings, instead of reading their old shape, adds a step to `_upgrades` in
`lib/common/migration.dart` under the next `upgradeVersion`. A step takes and returns the `Config`, runs once on an
install that already had settings, and never on a new one. Leave `currentVersion` for changes to the stored format:
backups carry it, and an older app refuses a backup stamped newer than its own, so bumping it for a reset would strand
backups between devices on different releases.

The database takes one migration step per release. The newest step in `lib/database/database.dart` has not shipped
while `schemaVersion` at the last release tag is below its number; a schema change then goes into that step, raising
`schemaVersion` and the step's condition together so a development install runs the step again, instead of adding a
step of its own. Every operation in it checks the shape it finds, a missing table or column or a column under its old
name, so it can run again on a database that went through part of it. Its tests start from the released shape.
