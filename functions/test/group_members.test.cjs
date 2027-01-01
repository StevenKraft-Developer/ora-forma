const assert = require("node:assert/strict");
const {after, beforeEach, test} = require("node:test");

const projectId = "demo-catholic-habits";

if (
  !["127.0.0.1:8080", "localhost:8080"].includes(
    process.env.FIRESTORE_EMULATOR_HOST,
  )
) {
  throw new Error("Tests require the local Firestore emulator on port 8080.");
}

process.env.GCLOUD_PROJECT = projectId;
process.env.GOOGLE_CLOUD_PROJECT = projectId;

const functionsTest = require("firebase-functions-test")({projectId});
const functions = require("../lib/index.js");
const {getFirestore, Timestamp} = require("firebase-admin/firestore");
const {getApps, deleteApp} = require("firebase-admin/app");

const db = getFirestore();
const groupId = "friday-fraternity";
const owner = "owner-a";
const member = "member-b";

const names = {[owner]: "Peter", [member]: " Andrew ", "member-c": "James"};

function call(name, uid, data = {}) {
  return functionsTest.wrap(functions[name])({
    data: {groupId, ...data},
    ...(uid ? {auth: {uid, token: {}}} : {}),
  });
}

const groupRef = () => db.collection("groups").doc(groupId);
const memberRef = (uid) => groupRef().collection("members").doc(uid);
const indexRef = (uid) =>
  db.collection("users").doc(uid).collection("groupMemberships").doc(groupId);

async function exists(reference) {
  return (await reference.get()).exists;
}

async function clearTestData() {
  for (const name of ["groups", "groupInvites", "users"]) {
    await db.recursiveDelete(db.collection(name));
  }
}

function rejectsWith(code, action) {
  return assert.rejects(action, (error) => error.code === code);
}

beforeEach(async () => {
  await clearTestData();
  await groupRef().set({name: "Friday", description: "", ownerUid: owner});

  for (const [uid, displayName] of Object.entries(names)) {
    await db.collection("users").doc(uid).set({
      displayName,
      email: `${uid}@example.com`,
    });
    await memberRef(uid).set({role: uid === owner ? "owner" : "member"});
    await indexRef(uid).set({joinedAt: Timestamp.now()});
  }
});

after(async () => {
  await clearTestData();
  functionsTest.cleanup();
  await Promise.all(getApps().map((app) => deleteApp(app)));
});

test("list: members see names and roles, and never emails", async () => {
  for (const uid of [owner, member]) {
    assert.deepEqual(await call("listGroupMembers", uid), {
      members: [
        {uid: owner, name: "Peter", role: "owner"},
        {uid: member, name: "Andrew", role: "member"},
        {uid: "member-c", name: "James", role: "member"},
      ],
    });
  }
});

test("list: handles missing, invalid, and oversized names", async () => {
  await db.collection("users").doc(owner).delete();
  await db.collection("users").doc(member).set({displayName: 5});
  await db.collection("users").doc("member-c").set({
    displayName: "a".repeat(500),
  });

  const {members} = await call("listGroupMembers", owner);
  const lengths = Object.fromEntries(
    members.map(({uid, name}) => [uid, name.length]));
  assert.deepEqual(lengths, {[owner]: 0, [member]: 0, "member-c": 80});
});

test("list: outsiders and signed-out callers are refused", async () => {
  await rejectsWith("unauthenticated", () => call("listGroupMembers", null));
  await rejectsWith("permission-denied", () =>
    call("listGroupMembers", "outsider"));
});

for (const [name, data] of Object.entries({
  removeGroupMember: {memberUid: "member-c"},
  transferGroupOwnership: {memberUid: "member-c"},
  deleteGroup: {groupName: "Friday"},
})) {
  test(`${name}: only the owner may call it`, async () => {
    await rejectsWith("unauthenticated", () => call(name, null, data));
    await rejectsWith("permission-denied", () => call(name, member, data));
    await rejectsWith("permission-denied", () => call(name, "outsider", data));

    assert.equal((await groupRef().get()).get("ownerUid"), owner);
    assert.equal((await groupRef().get()).get("isDeleting"), undefined);
    assert.equal((await memberRef("member-c").get()).get("role"), "member");
  });
}

test("remove: takes away access, and may be repeated", async () => {
  await call("removeGroupMember", owner, {memberUid: member});
  await call("removeGroupMember", owner, {memberUid: member});

  assert.equal(await exists(memberRef(member)), false);
  assert.equal(await exists(indexRef(member)), false);
  assert.equal(await exists(memberRef("member-c")), true);
});

test("remove: the owner cannot remove themselves", async () => {
  await rejectsWith("invalid-argument", () =>
    call("removeGroupMember", owner, {memberUid: owner}));
  assert.equal(await exists(memberRef(owner)), true);
});

test("remove: only a newer invitation lets the member back in", async () => {
  const older = await call("createGroupInvite", owner);
  await call("removeGroupMember", owner, {memberUid: member});

  await rejectsWith("failed-precondition", () =>
    call("joinGroup", member, {inviteCode: older.inviteCode}));
  assert.equal(await exists(memberRef(member)), false);

  // The older invitation still works for anyone else.
  await call("joinGroup", "newcomer", {inviteCode: older.inviteCode});

  const newer = await call("createGroupInvite", owner);
  await call("joinGroup", member, {inviteCode: newer.inviteCode});
  assert.equal((await memberRef(member).get()).get("role"), "member");
  assert.equal(await exists(indexRef(member)), true);
});

test("remove: leaving voluntarily does not block older invitations", async () => {
  const {inviteCode} = await call("createGroupInvite", owner);
  await call("leaveGroup", member);

  const result = await call("joinGroup", member, {inviteCode});
  assert.equal(result.status, "joined");
});

test("transfer: swaps roles and notifies both people", async () => {
  await call("transferGroupOwnership", owner, {memberUid: member});

  assert.equal((await groupRef().get()).get("ownerUid"), member);
  assert.equal((await memberRef(member).get()).get("role"), "owner");
  assert.equal((await memberRef(owner).get()).get("role"), "member");
  for (const uid of [owner, member]) {
    const index = await indexRef(uid).get();
    assert.ok(index.get("updatedAt") instanceof Timestamp);
    assert.ok(index.get("joinedAt") instanceof Timestamp);
  }

  await rejectsWith("permission-denied", () =>
    call("createGroupInvite", owner));
  await call("createGroupInvite", member);
  await call("leaveGroup", owner);
});

test("transfer: requires another current member", async () => {
  await rejectsWith("invalid-argument", () =>
    call("transferGroupOwnership", owner, {memberUid: owner}));
  await rejectsWith("not-found", () =>
    call("transferGroupOwnership", owner, {memberUid: "outsider"}));
  assert.equal((await groupRef().get()).get("ownerUid"), owner);
});

test("delete: requires the group's name", async () => {
  for (const groupName of [undefined, "", "friday", 5]) {
    await rejectsWith("invalid-argument", () =>
      call("deleteGroup", owner, {groupName}));
  }
  assert.equal((await groupRef().get()).get("isDeleting"), undefined);
});

test("delete: removes the group but keeps personal data", async () => {
  await call("createGroupHabit", owner, {title: "Rosary"});
  await call("createGroupMeeting", owner, {
    title: "Dinner",
    startsAt: new Date(Date.now() + 60 * 60 * 1000).toISOString(),
  });
  await call("createGroupInvite", owner);
  await call("removeGroupMember", owner, {memberUid: "member-c"});

  const dailyLog = db
    .collection("users").doc(member).collection("dailyLogs").doc("2026-06-10");
  await dailyLog.set({completedHabitIds: ["rosary"]});
  const otherGroup = db.collection("groups").doc("other");
  await otherGroup.set({name: "Other", ownerUid: owner});
  await db.collection("groupInvites").doc("other").set({groupId: "other"});

  await call("deleteGroup", owner, {groupName: "Friday"});

  assert.equal(await exists(groupRef()), false);
  assert.deepEqual(await groupRef().listCollections(), []);
  for (const uid of [owner, member]) {
    assert.equal(await exists(indexRef(uid)), false);
    assert.equal(await exists(db.collection("users").doc(uid)), true);
  }
  assert.equal(await exists(dailyLog), true);
  assert.equal(await exists(otherGroup), true);

  const invites = await db.collection("groupInvites").get();
  assert.deepEqual(invites.docs.map(({id}) => id), ["other"]);
});

test("delete: an interrupted deletion blocks changes but can resume", async () => {
  const {inviteCode} = await call("createGroupInvite", owner);
  await groupRef().update({isDeleting: true});

  await rejectsWith("failed-precondition", () =>
    call("joinGroup", "newcomer", {inviteCode}));
  await rejectsWith("failed-precondition", () =>
    call("createGroupHabit", owner, {title: "Rosary"}));

  await call("deleteGroup", owner, {groupName: "Friday"});
  assert.equal(await exists(groupRef()), false);
});
