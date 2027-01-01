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
const hour = 60 * 60 * 1000;

const inHours = (hours) => new Date(Date.now() + hours * hour).toISOString();

const operations = {
  createGroupMeeting: {title: "Dinner", startsAt: inHours(24)},
  updateGroupMeeting: {
    meetingId: "existing",
    title: "Dinner",
    startsAt: inHours(24),
  },
  setGroupMeetingCancelled: {meetingId: "existing", cancelled: true},
};

function call(name, uid, data) {
  return functionsTest.wrap(functions[name])({
    data: {groupId, ...data},
    ...(uid ? {auth: {uid, token: {}}} : {}),
  });
}

function meetings() {
  return db.collection("groups").doc(groupId).collection("meetings");
}

async function readMeeting(meetingId) {
  return (await meetings().doc(meetingId).get()).data();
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
    await meetings().doc("existing").set({
      title: "Original",
      startsAt: Timestamp.fromMillis(Date.now() + hour),
      isCancelled: false,
    });

    await rejectsWith("unauthenticated", () => call(name, null, data));
    await rejectsWith("permission-denied", () => call(name, member, data));
    await rejectsWith("permission-denied", () => call(name, "outsider", data));

    assert.equal((await meetings().get()).size, 1);
    assert.equal((await readMeeting("existing")).title, "Original");
    assert.equal((await readMeeting("existing")).isCancelled, false);
  });
}

test("create: stores trimmed details", async () => {
  const startsAt = inHours(24);
  const {meetingId} = await call("createGroupMeeting", owner, {
    title: "  Formation night ",
    location: " Parish hall ",
    notes: "  ",
    startsAt,
  });

  const meeting = await readMeeting(meetingId);
  assert.equal(meeting.title, "Formation night");
  assert.equal(meeting.location, "Parish hall");
  assert.equal(meeting.notes, null);
  assert.equal(meeting.isCancelled, false);
  assert.equal(meeting.startsAt.toDate().toISOString(), startsAt);
});

test("create: rejects invalid details", async () => {
  const valid = {title: "Dinner", startsAt: inHours(24)};

  for (const change of [
    {title: "  "},
    {title: 5},
    {title: "a".repeat(101)},
    {location: 5},
    {location: "a".repeat(201)},
    {notes: "a".repeat(1001)},
    {startsAt: undefined},
    {startsAt: 5},
    {startsAt: "tomorrow"},
    {startsAt: "2030-01-04T19:00:00"},
    {startsAt: "2030-13-40T19:00:00Z"},
    {startsAt: inHours(-1)},
    {startsAt: inHours(3 * 366 * 24)},
  ]) {
    await rejectsWith("invalid-argument", () =>
      call("createGroupMeeting", owner, {...valid, ...change}));
  }
});

test("create: limits upcoming meetings but ignores past ones", async () => {
  const batch = db.batch();
  for (let index = 0; index < 50; index++) {
    batch.set(meetings().doc(`meeting-${index}`), {
      startsAt: Timestamp.fromMillis(Date.now() + (index === 0 ? -1 : 1) * hour),
    });
  }
  await batch.commit();

  await call("createGroupMeeting", owner, operations.createGroupMeeting);
  await rejectsWith("failed-precondition", () =>
    call("createGroupMeeting", owner, operations.createGroupMeeting));
});

test("update: changes details and clears omitted ones", async () => {
  const {meetingId} = await call("createGroupMeeting", owner, {
    title: "Dinner",
    location: "Parish hall",
    startsAt: inHours(24),
  });
  const startsAt = inHours(48);

  await call("updateGroupMeeting", owner, {
    meetingId,
    title: "Breakfast",
    startsAt,
  });

  const meeting = await readMeeting(meetingId);
  assert.equal(meeting.title, "Breakfast");
  assert.equal(meeting.location, null);
  assert.equal(meeting.startsAt.toDate().toISOString(), startsAt);
});

test("update: a started meeting can be corrected but not moved back", async () => {
  const startsAt = inHours(-1);
  await meetings().doc("started").set({
    title: "Dinner",
    startsAt: Timestamp.fromDate(new Date(startsAt)),
    isCancelled: false,
  });

  await call("updateGroupMeeting", owner, {
    meetingId: "started",
    title: "Dinner",
    location: "Room 2",
    startsAt,
  });
  assert.equal((await readMeeting("started")).location, "Room 2");

  await rejectsWith("invalid-argument", () =>
    call("updateGroupMeeting", owner, {
      meetingId: "started",
      title: "Dinner",
      startsAt: inHours(-2),
    }));
});

test("cancel and restore: keep the meeting and its details", async () => {
  const {meetingId} = await call(
    "createGroupMeeting", owner, operations.createGroupMeeting);

  for (const cancelled of [true, true, false]) {
    await call("setGroupMeetingCancelled", owner, {meetingId, cancelled});
    assert.equal((await readMeeting(meetingId)).isCancelled, cancelled);
  }
  assert.equal((await readMeeting(meetingId)).title, "Dinner");

  await rejectsWith("invalid-argument", () =>
    call("setGroupMeetingCancelled", owner, {meetingId, cancelled: "yes"}));
});

test("changes to a missing meeting are rejected", async () => {
  for (const name of ["updateGroupMeeting", "setGroupMeetingCancelled"]) {
    await rejectsWith("not-found", () =>
      call(name, owner, {...operations[name], meetingId: "missing"}));
  }
});
