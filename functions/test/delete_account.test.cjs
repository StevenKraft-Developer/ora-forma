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
const {getAuth} = require("firebase-admin/auth");

const db = getFirestore();
const uid = "leaving-user";
const now = () => Math.floor(Date.now() / 1000);

// These tests run without the Auth emulator.
let deletedSignIns;
let signInFailure;
getAuth().deleteUser = async (deletedUid) => {
  if (signInFailure) throw signInFailure;
  deletedSignIns.push(deletedUid);
};

function deleteAccount(auth = {uid, token: {auth_time: now()}}) {
  return functionsTest.wrap(functions.deleteAccount)({data: null, auth});
}

async function exists(path) {
  return (await db.doc(path).get()).exists;
}

async function clearTestData() {
  for (const name of ["groups", "groupInvites", "users", "deletedAccounts"]) {
    await db.recursiveDelete(db.collection(name));
  }
}

function rejectsWith(code, action) {
  return assert.rejects(action, (error) => error.code === code);
}

beforeEach(async () => {
  deletedSignIns = [];
  signInFailure = null;
  await clearTestData();

  const batch = db.batch();
  for (const [path, data] of Object.entries({
    [`users/${uid}`]: {email: "leaving@example.com"},
    [`users/${uid}/habits/prayer`]: {title: "Prayer"},
    [`users/${uid}/dailyLogs/2026-06-10`]: {completedHabitIds: ["prayer"]},
    [`users/${uid}/meta/habits`]: {initialized: true},
    [`users/${uid}/groupMemberships/friday`]: {joinedAt: Timestamp.now()},
    "users/other": {email: "other@example.com"},
    "users/other/habits/prayer": {title: "Prayer"},
    "groups/friday": {name: "Friday", ownerUid: "other"},
    "groups/friday/members/other": {role: "owner"},
    [`groups/friday/members/${uid}`]: {role: "member"},
    "groupInvites/used": {groupId: "friday", createdBy: "other", usedBy: uid},
    "groupInvites/open": {groupId: "friday", createdBy: "other", usedBy: null},
  })) {
    batch.set(db.doc(path), data);
  }
  await batch.commit();
});

after(async () => {
  await clearTestData();
  functionsTest.cleanup();
  await Promise.all(getApps().map((app) => deleteApp(app)));
});

test("deletes the account and leaves everyone else's data", async () => {
  assert.deepEqual(await deleteAccount(), {status: "deleted"});

  assert.deepEqual(deletedSignIns, [uid]);
  assert.equal(await exists(`users/${uid}`), false);
  assert.deepEqual(await db.doc(`users/${uid}`).listCollections(), []);
  assert.equal(await exists(`groups/friday/members/${uid}`), false);
  assert.equal(await exists("groupInvites/used"), false);

  const record = await db.doc(`deletedAccounts/${uid}`).get();
  assert.deepEqual(Object.keys(record.data()), ["deletedAt"]);

  for (const path of [
    "users/other",
    "users/other/habits/prayer",
    "groups/friday",
    "groups/friday/members/other",
    "groupInvites/open",
  ]) {
    assert.equal(await exists(path), true, path);
  }
});

test("requires a recent sign-in", async () => {
  await rejectsWith("unauthenticated", () => deleteAccount(null));

  for (const token of [{}, {auth_time: now() - 6 * 60}]) {
    await rejectsWith("permission-denied", () => deleteAccount({uid, token}));
  }

  assert.equal(await exists(`users/${uid}`), true);
  assert.deepEqual(deletedSignIns, []);
});

test("refuses while the user owns a group, changing nothing", async () => {
  await db.doc("groups/mine").set({name: "Mine", ownerUid: uid});

  await rejectsWith("failed-precondition", () => deleteAccount());

  assert.equal(await exists(`users/${uid}/habits/prayer`), true);
  assert.equal(await exists(`groups/friday/members/${uid}`), true);
  assert.deepEqual(deletedSignIns, []);
});

test("can be retried when removing the sign-in fails", async () => {
  signInFailure = new Error("unavailable");
  await rejectsWith("internal", () => deleteAccount());
  // Recording it now would lock the user out of trying again.
  assert.equal(await exists(`deletedAccounts/${uid}`), false);

  signInFailure = null;
  await deleteAccount();
  assert.deepEqual(deletedSignIns, [uid]);
});
