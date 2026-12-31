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

const operations = {
  createGroupHabit: {title: "Rosary"},
  updateGroupHabit: {habitId: "existing", title: "Rosary"},
  setGroupHabitArchived: {habitId: "existing", archived: true},
  deleteGroupHabit: {habitId: "existing"},
};

function call(name, uid, data) {
  return functionsTest.wrap(functions[name])({
    data: {groupId, ...data},
    ...(uid ? {auth: {uid, token: {}}} : {}),
  });
}

function habitRef(habitId) {
  return db.collection("groups").doc(groupId).collection("habits").doc(habitId);
}

async function readHabit(habitId) {
  return (await habitRef(habitId).get()).data();
}

async function clearTestData() {
  await db.recursiveDelete(db.collection("groups"));
}

function rejectsWith(code, action) {
  return assert.rejects(action, (error) => error.code === code);
}

beforeEach(async () => {
  await clearTestData();

  const groupRef = db.collection("groups").doc(groupId);
  await groupRef.set({name: "Friday", description: "", ownerUid: owner});
  await groupRef.collection("members").doc(owner).set({role: "owner"});
  await groupRef.collection("members").doc(member).set({role: "member"});
});

after(async () => {
  await clearTestData();
  functionsTest.cleanup();
  await Promise.all(getApps().map((app) => deleteApp(app)));
});

for (const [name, data] of Object.entries(operations)) {
  test(`${name}: only the owner may call it`, async () => {
    const now = Timestamp.now();
    const original = {
      title: "Original",
      description: null,
      sortOrder: 0,
      isArchived: false,
      activePeriods: [{from: now, to: null}],
      createdAt: now,
      updatedAt: now,
    };
    await habitRef("existing").set(original);

    await rejectsWith("unauthenticated", () => call(name, null, data));
    await rejectsWith("permission-denied", () => call(name, member, data));
    await rejectsWith("permission-denied", () => call(name, "outsider", data));

    assert.equal((await readHabit("existing")).title, "Original");
    assert.equal((await readHabit("existing")).isArchived, false);
  });
}

test("create: stores trimmed text, order, and an open active period", async () => {
  const first = await call("createGroupHabit", owner, {
    title: "  Rosary ",
    description: " One decade ",
  });
  const second = await call("createGroupHabit", owner, {title: "Fasting"});

  const rosary = await readHabit(first.habitId);
  assert.equal(rosary.title, "Rosary");
  assert.equal(rosary.description, "One decade");
  assert.equal(rosary.sortOrder, 0);
  assert.equal(rosary.isArchived, false);
  assert.equal(rosary.activePeriods.length, 1);
  assert.equal(rosary.activePeriods[0].to, null);

  const fasting = await readHabit(second.habitId);
  assert.equal(fasting.sortOrder, 1);
  assert.equal(fasting.description, null);
});

test("create: rejects invalid text", async () => {
  for (const data of [
    {},
    {title: "   "},
    {title: 5},
    {title: "a".repeat(101)},
    {title: "Rosary", description: 5},
    {title: "Rosary", description: "a".repeat(301)},
  ]) {
    await rejectsWith("invalid-argument", () =>
      call("createGroupHabit", owner, data));
  }
});

test("create: stops at 50 habits", async () => {
  for (let index = 0; index < 50; index++) {
    await habitRef(`habit-${index}`).set({sortOrder: index});
  }

  await rejectsWith("failed-precondition", () =>
    call("createGroupHabit", owner, {title: "One too many"}));
});

test("update: changes text without touching active periods", async () => {
  const {habitId} = await call("createGroupHabit", owner, {
    title: "Rosary",
    description: "One decade",
  });
  const before = await readHabit(habitId);

  await call("updateGroupHabit", owner, {habitId, title: "Full Rosary"});

  const updated = await readHabit(habitId);
  assert.equal(updated.title, "Full Rosary");
  assert.equal(updated.description, null);
  assert.deepEqual(updated.activePeriods, before.activePeriods);
});

test("archive and restore: records each active period once", async () => {
  const {habitId} = await call("createGroupHabit", owner, {title: "Rosary"});
  const archive = (archived) =>
    call("setGroupHabitArchived", owner, {habitId, archived});

  await archive(true);
  await archive(true);
  let habit = await readHabit(habitId);
  assert.equal(habit.isArchived, true);
  assert.equal(habit.activePeriods.length, 1);
  assert.ok(habit.activePeriods[0].to instanceof Timestamp);

  await archive(false);
  await archive(false);
  habit = await readHabit(habitId);
  assert.equal(habit.isArchived, false);
  assert.equal(habit.activePeriods.length, 2);
  assert.equal(habit.activePeriods[1].to, null);
});

test("delete: allowed within 24 hours, refused afterwards", async () => {
  const {habitId} = await call("createGroupHabit", owner, {title: "Mistake"});
  await call("deleteGroupHabit", owner, {habitId});
  assert.equal(await readHabit(habitId), undefined);

  const created = await call("createGroupHabit", owner, {title: "Rosary"});
  await habitRef(created.habitId).update({
    createdAt: Timestamp.fromMillis(Date.now() - 25 * 60 * 60 * 1000),
  });

  await rejectsWith("failed-precondition", () =>
    call("deleteGroupHabit", owner, {habitId: created.habitId}));
  assert.equal((await readHabit(created.habitId)).title, "Rosary");
});

test("changes to a missing habit are rejected", async () => {
  for (const name of [
    "updateGroupHabit",
    "setGroupHabitArchived",
    "deleteGroupHabit",
  ]) {
    await rejectsWith("not-found", () =>
      call(name, owner, {...operations[name], habitId: "missing"}));
  }
});
