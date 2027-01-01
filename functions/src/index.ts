/**
 * Import function triggers from their respective submodules:
 *
 * import {onCall} from "firebase-functions/v2/https";
 * import {onDocumentWritten} from "firebase-functions/v2/firestore";
 *
 * See a full list of supported triggers at https://firebase.google.com/docs/functions
 */

import {initializeApp} from "firebase-admin/app";
import {getAuth} from "firebase-admin/auth";
import {
  type CollectionReference,
  type DocumentReference,
  type DocumentSnapshot,
  FieldValue,
  getFirestore,
  Timestamp,
  type Transaction,
} from "firebase-admin/firestore";
import {setGlobalOptions} from "firebase-functions";
import {HttpsError, onCall} from "firebase-functions/v2/https";
import * as logger from "firebase-functions/logger";
import {randomBytes} from "node:crypto";

initializeApp();

setGlobalOptions({
  maxInstances: 10,
});

const db = getFirestore();

interface CreateGroupResult {
  groupId: string;
}

function validateGroupInput(data: unknown): {
  name: string;
  description: string;
} {
  if (typeof data !== "object" || data === null || Array.isArray(data)) {
    throw new HttpsError(
      "invalid-argument",
      "Provide a group name and an optional description.",
    );
  }

  const input = data as Record<string, unknown>;

  if (typeof input.name !== "string") {
    throw new HttpsError(
      "invalid-argument",
      "Group name must be text.",
    );
  }

  const name = input.name.trim();

  if (name.length < 1 || name.length > 80) {
    throw new HttpsError(
      "invalid-argument",
      "Group name must contain between 1 and 80 characters.",
    );
  }

  if (
    input.description !== undefined &&
    typeof input.description !== "string"
  ) {
    throw new HttpsError(
      "invalid-argument",
      "Group description must be text.",
    );
  }

  const description =
    typeof input.description === "string"
      ? input.description.trim()
      : "";

  if (description.length > 500) {
    throw new HttpsError(
      "invalid-argument",
      "Group description must contain no more than 500 characters.",
    );
  }

  return {name, description};
}

export const createGroup = onCall(
  async (request): Promise<CreateGroupResult> => {
    if (!request.auth) {
      throw new HttpsError(
        "unauthenticated",
        "Sign in before creating a group.",
      );
    }

    const uid = request.auth.uid;
    const {name, description} = validateGroupInput(request.data);

    const groupRef = db.collection("groups").doc();
    const memberRef = groupRef.collection("members").doc(uid);
    const membershipIndexRef = db
      .collection("users")
      .doc(uid)
      .collection("groupMemberships")
      .doc(groupRef.id);

    const batch = db.batch();

    batch.create(groupRef, {
      name,
      description,
      ownerUid: uid,
      createdAt: FieldValue.serverTimestamp(),
    });

    batch.create(memberRef, {
      role: "owner",
      joinedAt: FieldValue.serverTimestamp(),
    });

    batch.create(membershipIndexRef, {
      joinedAt: FieldValue.serverTimestamp(),
    });

    try {
      await batch.commit();
    } catch (error) {
      logger.error("createGroup failed to save group documents", {
        groupId: groupRef.id,
        error,
      });

      throw new HttpsError(
        "internal",
        "The group could not be created. Please try again.",
      );
    }

    return {
      groupId: groupRef.id,
    };
  },
);
interface CreateGroupInviteResult {
  inviteCode: string;
  expiresAt: string;
}

export const createGroupInvite = onCall(
  async (request): Promise<CreateGroupInviteResult> => {
    if (!request.auth) {
      throw new HttpsError(
        "unauthenticated",
        "Sign in before creating an invitation.",
      );
    }

    const data: unknown = request.data;

    if (
      typeof data !== "object" ||
      data === null ||
      Array.isArray(data)
    ) {
      throw new HttpsError(
        "invalid-argument",
        "Provide a valid group ID.",
      );
    }

    const input = data as Record<string, unknown>;

    if (
      typeof input.groupId !== "string" ||
      !/^[A-Za-z0-9_-]{1,128}$/.test(input.groupId)
    ) {
      throw new HttpsError(
        "invalid-argument",
        "Provide a valid group ID.",
      );
    }

    const uid = request.auth.uid;
    const groupId = input.groupId;
    const groupRef = db.collection("groups").doc(groupId);
    const ownerMembershipRef = groupRef.collection("members").doc(uid);

    const inviteCode = randomBytes(32).toString("hex");
    const inviteRef = db.collection("groupInvites").doc(inviteCode);

    const sevenDaysInMilliseconds = 7 * 24 * 60 * 60 * 1000;
    const expiresAt = Timestamp.fromMillis(
      Date.now() + sevenDaysInMilliseconds,
    );

    try {
      await db.runTransaction(async (transaction) => {
        const group = await transaction.get(groupRef);
        const membership = await transaction.get(ownerMembershipRef);

        if (
          !group.exists ||
          group.get("ownerUid") !== uid ||
          !membership.exists ||
          membership.get("role") !== "owner"
        ) {
          throw new HttpsError(
            "permission-denied",
            "Only the group owner can create an invitation.",
          );
        }

        transaction.create(inviteRef, {
          groupId,
          createdBy: uid,
          createdAt: FieldValue.serverTimestamp(),
          expiresAt,
          usedBy: null,
          usedAt: null,
        });
      });
    } catch (error) {
      if (error instanceof HttpsError) {
        throw error;
      }

            logger.error("createGroupInvite failed", {
        groupId,
      });

      throw new HttpsError(
        "internal",
        "The invitation could not be created. Please try again.",
      );
    }

    return {
      inviteCode,
      expiresAt: expiresAt.toDate().toISOString(),
    };
  },
);
interface JoinGroupResult {
  groupId: string;
  status: "joined" | "already-member";
}

export const joinGroup = onCall(
  async (request): Promise<JoinGroupResult> => {
    if (!request.auth) {
      throw new HttpsError(
        "unauthenticated",
        "Sign in before joining a group.",
      );
    }

    const data: unknown = request.data;

    if (
      typeof data !== "object" ||
      data === null ||
      Array.isArray(data)
    ) {
      throw new HttpsError(
        "invalid-argument",
        "Provide a valid invitation code.",
      );
    }

    const input = data as Record<string, unknown>;

    if (typeof input.inviteCode !== "string") {
      throw new HttpsError(
        "invalid-argument",
        "Provide a valid invitation code.",
      );
    }

    const inviteCode = input.inviteCode.trim();

    if (!/^[a-f0-9]{64}$/.test(inviteCode)) {
      throw new HttpsError(
        "invalid-argument",
        "Provide a valid invitation code.",
      );
    }

    const uid = request.auth.uid;
    const inviteRef = db.collection("groupInvites").doc(inviteCode);

    try {
      return await db.runTransaction(
        async (transaction): Promise<JoinGroupResult> => {
          const invite = await transaction.get(inviteRef);

          if (!invite.exists) {
            throw new HttpsError(
              "failed-precondition",
              "This invitation is unavailable.",
            );
          }

          const groupId: unknown = invite.get("groupId");

          if (
            typeof groupId !== "string" ||
            !/^[A-Za-z0-9_-]{1,128}$/.test(groupId)
          ) {
            throw new HttpsError(
              "failed-precondition",
              "This invitation is unavailable.",
            );
          }

          const groupRef = db.collection("groups").doc(groupId);
          const memberRef = groupRef.collection("members").doc(uid);
          const membershipIndexRef = db
            .collection("users")
            .doc(uid)
            .collection("groupMemberships")
            .doc(groupId);

          const removalRef = groupRef.collection("removedMembers").doc(uid);

          const group = await transaction.get(groupRef);
          const membership = await transaction.get(memberRef);
          const removal = await transaction.get(removalRef);

          if (!group.exists || group.get("isDeleting") === true) {
            throw new HttpsError(
              "failed-precondition",
              "This invitation is unavailable.",
            );
          }

          if (membership.exists) {
            return {
              groupId,
              status: "already-member",
            };
          }

          const expiresAt: unknown = invite.get("expiresAt");

          if (
            !(expiresAt instanceof Timestamp) ||
            expiresAt.toMillis() <= Date.now() ||
            invite.get("usedBy") !== null ||
            invite.get("usedAt") !== null
          ) {
            throw new HttpsError(
              "failed-precondition",
              "This invitation is expired or has already been used.",
            );
          }

          // A removed member needs an invitation created after their removal.
          if (removal.exists) {
            const createdAt: unknown = invite.get("createdAt");
            const removedAt = removal.get("removedAt") as Timestamp;

            if (
              !(createdAt instanceof Timestamp) ||
              createdAt.toMillis() <= removedAt.toMillis()
            ) {
              throw new HttpsError(
                "failed-precondition",
                "Ask the group owner for a new invitation.",
              );
            }

            transaction.delete(removalRef);
          }

          transaction.create(memberRef, {
            role: "member",
            joinedAt: FieldValue.serverTimestamp(),
          });

          transaction.set(membershipIndexRef, {
            joinedAt: FieldValue.serverTimestamp(),
          });

          transaction.update(inviteRef, {
            usedBy: uid,
            usedAt: FieldValue.serverTimestamp(),
          });

          return {
            groupId,
            status: "joined",
          };
        },
      );
    } catch (error) {
      if (error instanceof HttpsError) {
        throw error;
      }

      // Do not log the invitation code or the raw database error,
      // which could contain the invitation document path.
      logger.error("joinGroup failed");

      throw new HttpsError(
        "internal",
        "The group could not be joined. Please try again.",
      );
    }
  },
);
interface LeaveGroupResult {
  groupId: string;
  status: "left" | "already-left";
}

export const leaveGroup = onCall(
  async (request): Promise<LeaveGroupResult> => {
    if (!request.auth) {
      throw new HttpsError(
        "unauthenticated",
        "Sign in before leaving a group.",
      );
    }

    const data: unknown = request.data;

    if (
      typeof data !== "object" ||
      data === null ||
      Array.isArray(data)
    ) {
      throw new HttpsError(
        "invalid-argument",
        "Provide a valid group ID.",
      );
    }

    const input = data as Record<string, unknown>;

    if (
      typeof input.groupId !== "string" ||
      !/^[A-Za-z0-9_-]{1,128}$/.test(input.groupId)
    ) {
      throw new HttpsError(
        "invalid-argument",
        "Provide a valid group ID.",
      );
    }

    const uid = request.auth.uid;
    const groupId = input.groupId;
    const groupRef = db.collection("groups").doc(groupId);
    const memberRef = groupRef.collection("members").doc(uid);
    const membershipIndexRef = db
      .collection("users")
      .doc(uid)
      .collection("groupMemberships")
      .doc(groupId);

    try {
      return await db.runTransaction(
        async (transaction): Promise<LeaveGroupResult> => {
          const group = await transaction.get(groupRef);
          const membership = await transaction.get(memberRef);

          const ownsGroup =
            group.exists && group.get("ownerUid") === uid;

          const hasOwnerRole =
            membership.exists && membership.get("role") === "owner";

          if (ownsGroup || hasOwnerRole) {
            throw new HttpsError(
              "failed-precondition",
              "The group owner cannot leave. Transfer or delete the group first.",
            );
          }

          if (membership.exists) {
            transaction.delete(memberRef);
          }

          transaction.delete(membershipIndexRef);

          return {
            groupId,
            status: membership.exists ? "left" : "already-left",
          };
        },
      );
    } catch (error) {
      if (error instanceof HttpsError) {
        throw error;
      }

      logger.error("leaveGroup failed", {
        groupId,
      });

      throw new HttpsError(
        "internal",
        "The group could not be left. Please try again.",
      );
    }
  },
);

// ---------------------------------------------------------------------------
// Group habits
//
// Stored at groups/{groupId}/habits/{habitId}. Members may read them; only the
// functions below may write them. Members' check-ins are never stored here:
// they stay in each member's own private daily logs.
// ---------------------------------------------------------------------------

const MAX_GROUP_HABITS = 50;
const GROUP_HABIT_DELETE_WINDOW_MS = 24 * 60 * 60 * 1000;
const DOCUMENT_ID_PATTERN = /^[A-Za-z0-9_-]{1,128}$/;

/** A span during which a habit was active. `to` is null while it still is. */
interface ActivePeriod {
  from: Timestamp;
  to: Timestamp | null;
}

function requireInput(data: unknown): Record<string, unknown> {
  if (typeof data !== "object" || data === null || Array.isArray(data)) {
    throw new HttpsError("invalid-argument", "Provide valid details.");
  }

  return data as Record<string, unknown>;
}

function requireDocumentId(
  input: Record<string, unknown>,
  field: "groupId" | "habitId" | "meetingId" | "memberUid",
): string {
  const value = input[field];

  if (typeof value !== "string" || !DOCUMENT_ID_PATTERN.test(value)) {
    throw new HttpsError("invalid-argument", `Provide a valid ${field}.`);
  }

  return value;
}

function validateHabitText(input: Record<string, unknown>): {
  title: string;
  description: string | null;
} {
  const title = typeof input.title === "string" ? input.title.trim() : "";

  if (title.length < 1 || title.length > 100) {
    throw new HttpsError(
      "invalid-argument",
      "Habit title must contain between 1 and 100 characters.",
    );
  }

  const rawDescription = input.description ?? null;

  if (rawDescription !== null && typeof rawDescription !== "string") {
    throw new HttpsError(
      "invalid-argument",
      "Habit description must be text.",
    );
  }

  const description = rawDescription?.trim() ?? "";

  if (description.length > 300) {
    throw new HttpsError(
      "invalid-argument",
      "Habit description must contain no more than 300 characters.",
    );
  }

  return {title, description: description === "" ? null : description};
}

/** Runs a transaction after confirming the caller owns the group. */
async function runAsOwner<T>(
  operation: string,
  uid: string,
  groupId: string,
  change: (
    transaction: Transaction,
    groupRef: DocumentReference,
    group: DocumentSnapshot,
  ) => Promise<T>,
  {allowDeleting = false} = {},
): Promise<T> {
  const groupRef = db.collection("groups").doc(groupId);

  try {
    return await db.runTransaction(async (transaction) => {
      const group = await transaction.get(groupRef);
      const membership = await transaction.get(
        groupRef.collection("members").doc(uid),
      );

      if (
        !group.exists ||
        group.get("ownerUid") !== uid ||
        !membership.exists ||
        membership.get("role") !== "owner"
      ) {
        throw new HttpsError(
          "permission-denied",
          "Only the group owner can do this.",
        );
      }

      if (group.get("isDeleting") === true && !allowDeleting) {
        throw new HttpsError(
          "failed-precondition",
          "This group is being deleted.",
        );
      }

      return change(transaction, groupRef, group);
    });
  } catch (error) {
    if (error instanceof HttpsError) {
      throw error;
    }

    logger.error(`${operation} failed`, {groupId, error});

    throw new HttpsError(
      "internal",
      "Your change could not be saved. Please try again.",
    );
  }
}

/** Runs a change to a group's habits or meetings as its owner. */
function runAsGroupOwner<T>(
  operation: string,
  uid: string,
  groupId: string,
  collection: "habits" | "meetings",
  change: (
    transaction: Transaction,
    collectionRef: CollectionReference,
  ) => Promise<T>,
): Promise<T> {
  return runAsOwner(operation, uid, groupId, (transaction, groupRef) =>
    change(transaction, groupRef.collection(collection)),
  );
}

async function requireExisting(
  transaction: Transaction,
  ref: DocumentReference,
  label: "habit" | "meeting",
): Promise<DocumentSnapshot> {
  const snapshot = await transaction.get(ref);

  if (!snapshot.exists) {
    throw new HttpsError("not-found", `This group ${label} no longer exists.`);
  }

  return snapshot;
}

function requireSignedIn(uid: string | undefined): string {
  if (!uid) {
    throw new HttpsError(
      "unauthenticated",
      "Sign in before managing a group.",
    );
  }

  return uid;
}

export const createGroupHabit = onCall(
  async (request): Promise<{habitId: string}> => {
    const uid = requireSignedIn(request.auth?.uid);

    const input = requireInput(request.data);
    const groupId = requireDocumentId(input, "groupId");
    const {title, description} = validateHabitText(input);

    return runAsGroupOwner(
      "createGroupHabit",
      uid,
      groupId,
      "habits",
      async (transaction, habitsRef) => {
        const existing = await transaction.get(habitsRef);

        if (existing.size >= MAX_GROUP_HABITS) {
          throw new HttpsError(
            "failed-precondition",
            `A group can have at most ${MAX_GROUP_HABITS} habits, ` +
              "including archived ones.",
          );
        }

        const sortOrder = existing.docs.reduce(
          (next, habit) => Math.max(next, Number(habit.get("sortOrder")) + 1),
          0,
        );

        const now = Timestamp.now();
        const habitRef = habitsRef.doc();

        transaction.create(habitRef, {
          title,
          description,
          sortOrder,
          isArchived: false,
          activePeriods: [{from: now, to: null}],
          createdAt: now,
          updatedAt: now,
        });

        return {habitId: habitRef.id};
      },
    );
  },
);

export const updateGroupHabit = onCall(
  async (request): Promise<{habitId: string}> => {
    const uid = requireSignedIn(request.auth?.uid);

    const input = requireInput(request.data);
    const groupId = requireDocumentId(input, "groupId");
    const habitId = requireDocumentId(input, "habitId");
    const {title, description} = validateHabitText(input);

    return runAsGroupOwner(
      "updateGroupHabit",
      uid,
      groupId,
      "habits",
      async (transaction, habitsRef) => {
        const habitRef = habitsRef.doc(habitId);
        await requireExisting(transaction, habitRef, "habit");

        transaction.update(habitRef, {
          title,
          description,
          updatedAt: Timestamp.now(),
        });

        return {habitId};
      },
    );
  },
);

export const setGroupHabitArchived = onCall(
  async (request): Promise<{habitId: string}> => {
    const uid = requireSignedIn(request.auth?.uid);

    const input = requireInput(request.data);
    const groupId = requireDocumentId(input, "groupId");
    const habitId = requireDocumentId(input, "habitId");
    const archived = input.archived;

    if (typeof archived !== "boolean") {
      throw new HttpsError(
        "invalid-argument",
        "Say whether the habit should be archived.",
      );
    }

    return runAsGroupOwner(
      "setGroupHabitArchived",
      uid,
      groupId,
      "habits",
      async (transaction, habitsRef) => {
        const habitRef = habitsRef.doc(habitId);
        const habit = await requireExisting(transaction, habitRef, "habit");

        // Repeating a request must not add or move an active period.
        if (habit.get("isArchived") === archived) {
          return {habitId};
        }

        const now = Timestamp.now();
        const periods = habit.get("activePeriods") as ActivePeriod[];

        const activePeriods: ActivePeriod[] = archived
          ? periods.map((period) =>
            period.to === null ? {from: period.from, to: now} : period,
          )
          : [...periods, {from: now, to: null}];

        transaction.update(habitRef, {
          isArchived: archived,
          activePeriods,
          updatedAt: now,
        });

        return {habitId};
      },
    );
  },
);

/** Permanent removal, for mistakes only. Older habits must be archived. */
export const deleteGroupHabit = onCall(
  async (request): Promise<{habitId: string}> => {
    const uid = requireSignedIn(request.auth?.uid);

    const input = requireInput(request.data);
    const groupId = requireDocumentId(input, "groupId");
    const habitId = requireDocumentId(input, "habitId");

    return runAsGroupOwner(
      "deleteGroupHabit",
      uid,
      groupId,
      "habits",
      async (transaction, habitsRef) => {
        const habitRef = habitsRef.doc(habitId);
        const habit = await requireExisting(transaction, habitRef, "habit");
        const createdAt = habit.get("createdAt") as Timestamp;

        if (Date.now() - createdAt.toMillis() > GROUP_HABIT_DELETE_WINDOW_MS) {
          throw new HttpsError(
            "failed-precondition",
            "Only a habit added in the last 24 hours can be deleted. " +
              "Archive it instead.",
          );
        }

        transaction.delete(habitRef);

        return {habitId};
      },
    );
  },
);

// ---------------------------------------------------------------------------
// Group meetings
//
// Stored at groups/{groupId}/meetings/{meetingId}. Members may read them; only
// the functions below may write them. Cancelled meetings are kept, so members
// can see that a meeting they expected is off.
// ---------------------------------------------------------------------------

const MAX_UPCOMING_MEETINGS = 50;
const MAX_MEETING_LEAD_MS = 2 * 366 * 24 * 60 * 60 * 1000;
const UTC_TIME_PATTERN = /^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(\.\d+)?Z$/;

interface MeetingDetails {
  title: string;
  location: string | null;
  notes: string | null;
  startsAt: Timestamp;
}

function optionalText(
  input: Record<string, unknown>,
  field: "location" | "notes",
  maxLength: number,
): string | null {
  const value = input[field] ?? null;

  if (value !== null && typeof value !== "string") {
    throw new HttpsError("invalid-argument", `Meeting ${field} must be text.`);
  }

  const text = value?.trim() ?? "";

  if (text.length > maxLength) {
    throw new HttpsError(
      "invalid-argument",
      `Meeting ${field} must contain no more than ${maxLength} characters.`,
    );
  }

  return text === "" ? null : text;
}

function validateMeeting(input: Record<string, unknown>): MeetingDetails {
  const title = typeof input.title === "string" ? input.title.trim() : "";

  if (title.length < 1 || title.length > 100) {
    throw new HttpsError(
      "invalid-argument",
      "Meeting topic must contain between 1 and 100 characters.",
    );
  }

  const startsAt =
    typeof input.startsAt === "string" && UTC_TIME_PATTERN.test(input.startsAt)
      ? Date.parse(input.startsAt)
      : NaN;

  if (Number.isNaN(startsAt)) {
    throw new HttpsError(
      "invalid-argument",
      "Provide a valid meeting date and time.",
    );
  }

  return {
    title,
    location: optionalText(input, "location", 200),
    notes: optionalText(input, "notes", 1000),
    startsAt: Timestamp.fromMillis(startsAt),
  };
}

function requireUpcoming(startsAt: Timestamp): void {
  const lead = startsAt.toMillis() - Date.now();

  if (lead <= 0 || lead > MAX_MEETING_LEAD_MS) {
    throw new HttpsError(
      "invalid-argument",
      "Choose a meeting time in the next two years.",
    );
  }
}

export const createGroupMeeting = onCall(
  async (request): Promise<{meetingId: string}> => {
    const uid = requireSignedIn(request.auth?.uid);

    const input = requireInput(request.data);
    const groupId = requireDocumentId(input, "groupId");
    const details = validateMeeting(input);
    requireUpcoming(details.startsAt);

    return runAsGroupOwner(
      "createGroupMeeting",
      uid,
      groupId,
      "meetings",
      async (transaction, meetingsRef) => {
        const now = Timestamp.now();
        const upcoming = await transaction.get(
          meetingsRef.where("startsAt", ">", now),
        );

        if (upcoming.size >= MAX_UPCOMING_MEETINGS) {
          throw new HttpsError(
            "failed-precondition",
            `A group can have at most ${MAX_UPCOMING_MEETINGS} upcoming ` +
              "meetings.",
          );
        }

        const meetingRef = meetingsRef.doc();

        transaction.create(meetingRef, {
          ...details,
          isCancelled: false,
          createdAt: now,
          updatedAt: now,
        });

        return {meetingId: meetingRef.id};
      },
    );
  },
);

export const updateGroupMeeting = onCall(
  async (request): Promise<{meetingId: string}> => {
    const uid = requireSignedIn(request.auth?.uid);

    const input = requireInput(request.data);
    const groupId = requireDocumentId(input, "groupId");
    const meetingId = requireDocumentId(input, "meetingId");
    const details = validateMeeting(input);

    return runAsGroupOwner(
      "updateGroupMeeting",
      uid,
      groupId,
      "meetings",
      async (transaction, meetingsRef) => {
        const meetingRef = meetingsRef.doc(meetingId);
        const meeting = await requireExisting(
          transaction,
          meetingRef,
          "meeting",
        );
        const previousStart = meeting.get("startsAt") as Timestamp;

        // Details can still be corrected once a meeting has started.
        if (!details.startsAt.isEqual(previousStart)) {
          requireUpcoming(details.startsAt);
        }

        transaction.update(meetingRef, {
          ...details,
          updatedAt: Timestamp.now(),
        });

        return {meetingId};
      },
    );
  },
);

export const setGroupMeetingCancelled = onCall(
  async (request): Promise<{meetingId: string}> => {
    const uid = requireSignedIn(request.auth?.uid);

    const input = requireInput(request.data);
    const groupId = requireDocumentId(input, "groupId");
    const meetingId = requireDocumentId(input, "meetingId");
    const cancelled = input.cancelled;

    if (typeof cancelled !== "boolean") {
      throw new HttpsError(
        "invalid-argument",
        "Say whether the meeting should be cancelled.",
      );
    }

    return runAsGroupOwner(
      "setGroupMeetingCancelled",
      uid,
      groupId,
      "meetings",
      async (transaction, meetingsRef) => {
        const meetingRef = meetingsRef.doc(meetingId);
        await requireExisting(transaction, meetingRef, "meeting");

        transaction.update(meetingRef, {
          isCancelled: cancelled,
          updatedAt: Timestamp.now(),
        });

        return {meetingId};
      },
    );
  },
);

// ---------------------------------------------------------------------------
// Group management
//
// Profiles are private, so members' display names are only available through
// listGroupMembers. Email addresses are never returned.
// ---------------------------------------------------------------------------

const MAX_DISPLAY_NAME_LENGTH = 80;
const DELETE_BATCH_SIZE = 200;

interface GroupMember {
  uid: string;
  name: string;
  role: "owner" | "member";
}

async function deleteDocuments(references: DocumentReference[]): Promise<void> {
  for (let start = 0; start < references.length; start += DELETE_BATCH_SIZE) {
    const batch = db.batch();
    references
      .slice(start, start + DELETE_BATCH_SIZE)
      .forEach((reference) => batch.delete(reference));
    await batch.commit();
  }
}

/** The user's own record of a group, which their app watches for changes. */
function membershipIndex(uid: string, groupId: string): DocumentReference {
  return db
    .collection("users")
    .doc(uid)
    .collection("groupMemberships")
    .doc(groupId);
}

function requireOtherMember(
  input: Record<string, unknown>,
  uid: string,
): string {
  const memberUid = requireDocumentId(input, "memberUid");

  if (memberUid === uid) {
    throw new HttpsError("invalid-argument", "Choose another member.");
  }

  return memberUid;
}

export const listGroupMembers = onCall(
  async (request): Promise<{members: GroupMember[]}> => {
    const uid = requireSignedIn(request.auth?.uid);
    const groupId = requireDocumentId(requireInput(request.data), "groupId");
    const membersRef = db
      .collection("groups")
      .doc(groupId)
      .collection("members");

    try {
      const memberships = await membersRef.get();

      if (!memberships.docs.some((membership) => membership.id === uid)) {
        throw new HttpsError(
          "permission-denied",
          "Only group members can see who is in the group.",
        );
      }

      const profiles = await db.getAll(
        ...memberships.docs.map(({id}) => db.collection("users").doc(id)),
        {fieldMask: ["displayName"]},
      );

      const members = memberships.docs.map((membership, index) => {
        const name: unknown = profiles[index].get("displayName");

        return {
          uid: membership.id,
          name:
            typeof name === "string"
              ? name.trim().slice(0, MAX_DISPLAY_NAME_LENGTH)
              : "",
          role:
            membership.get("role") === "owner"
              ? ("owner" as const)
              : ("member" as const),
        };
      });

      members.sort(
        (a, b) =>
          Number(b.role === "owner") - Number(a.role === "owner") ||
          a.name.localeCompare(b.name) ||
          a.uid.localeCompare(b.uid),
      );

      return {members};
    } catch (error) {
      if (error instanceof HttpsError) {
        throw error;
      }

      logger.error("listGroupMembers failed", {groupId, error});

      throw new HttpsError(
        "internal",
        "The members could not be loaded. Please try again.",
      );
    }
  },
);

export const removeGroupMember = onCall(
  async (request): Promise<{groupId: string}> => {
    const uid = requireSignedIn(request.auth?.uid);

    const input = requireInput(request.data);
    const groupId = requireDocumentId(input, "groupId");
    const memberUid = requireOtherMember(input, uid);

    return runAsOwner(
      "removeGroupMember",
      uid,
      groupId,
      async (transaction, groupRef) => {
        const memberRef = groupRef.collection("members").doc(memberUid);
        const membership = await transaction.get(memberRef);

        // They may have just left, or this may be a repeated request.
        if (!membership.exists) return {groupId};

        transaction.delete(memberRef);
        transaction.delete(membershipIndex(memberUid, groupId));
        transaction.set(groupRef.collection("removedMembers").doc(memberUid), {
          removedAt: FieldValue.serverTimestamp(),
        });

        return {groupId};
      },
    );
  },
);

export const transferGroupOwnership = onCall(
  async (request): Promise<{groupId: string}> => {
    const uid = requireSignedIn(request.auth?.uid);

    const input = requireInput(request.data);
    const groupId = requireDocumentId(input, "groupId");
    const memberUid = requireOtherMember(input, uid);

    return runAsOwner(
      "transferGroupOwnership",
      uid,
      groupId,
      async (transaction, groupRef) => {
        const membersRef = groupRef.collection("members");
        const membership = await transaction.get(membersRef.doc(memberUid));

        if (!membership.exists) {
          throw new HttpsError(
            "not-found",
            "This person is no longer in the group.",
          );
        }

        transaction.update(groupRef, {ownerUid: memberUid});
        transaction.update(membersRef.doc(memberUid), {role: "owner"});
        transaction.update(membersRef.doc(uid), {role: "member"});

        // Touching both records tells each person's app to reload.
        for (const personUid of [uid, memberUid]) {
          transaction.set(
            membershipIndex(personUid, groupId),
            {updatedAt: FieldValue.serverTimestamp()},
            {merge: true},
          );
        }

        return {groupId};
      },
    );
  },
);

/**
 * Permanently deletes a group for everyone in it.
 *
 * This takes several steps, so the group is first marked as being deleted to
 * stop new joins and changes. The owner's access goes last, so that they can
 * try again if a step fails.
 */
export const deleteGroup = onCall(
  async (request): Promise<{groupId: string}> => {
    const uid = requireSignedIn(request.auth?.uid);

    const input = requireInput(request.data);
    const groupId = requireDocumentId(input, "groupId");

    await runAsOwner(
      "deleteGroup",
      uid,
      groupId,
      async (transaction, groupRef, group) => {
        if (input.groupName !== group.get("name")) {
          throw new HttpsError(
            "invalid-argument",
            "Enter the group's name to confirm.",
          );
        }

        transaction.update(groupRef, {isDeleting: true});
      },
      {allowDeleting: true},
    );

    const groupRef = db.collection("groups").doc(groupId);

    try {
      for (const name of ["habits", "meetings", "removedMembers"]) {
        await db.recursiveDelete(groupRef.collection(name));
      }

      const invites = await db
        .collection("groupInvites")
        .where("groupId", "==", groupId)
        .get();
      const memberships = await groupRef.collection("members").get();

      const references = [
        ...invites.docs.map((invite) => invite.ref),
        ...memberships.docs
          .filter((membership) => membership.id !== uid)
          .flatMap((membership) => [
            membershipIndex(membership.id, groupId),
            membership.ref,
          ]),
      ];

      await deleteDocuments(references);

      const lastBatch = db.batch();
      lastBatch.delete(groupRef.collection("members").doc(uid));
      lastBatch.delete(membershipIndex(uid, groupId));
      lastBatch.delete(groupRef);
      await lastBatch.commit();
    } catch (error) {
      logger.error("deleteGroup failed", {groupId, error});

      throw new HttpsError(
        "internal",
        "The group could not be fully deleted. Please try again.",
      );
    }

    return {groupId};
  },
);

// ---------------------------------------------------------------------------
// Account deletion
// ---------------------------------------------------------------------------

const RECENT_SIGN_IN_SECONDS = 5 * 60;

/**
 * Permanently deletes the caller's account and personal data.
 *
 * The sign-in is deleted after the data, so that the user can try again if a
 * step fails.
 */
export const deleteAccount = onCall(
  async (request): Promise<{status: "deleted"}> => {
    if (!request.auth) {
      throw new HttpsError(
        "unauthenticated",
        "Sign in before deleting your account.",
      );
    }

    const {uid, token} = request.auth;
    const signedInAt = Number(token.auth_time);

    // The app asks for the password again just before calling this.
    if (!(Date.now() / 1000 - signedInAt <= RECENT_SIGN_IN_SECONDS)) {
      throw new HttpsError(
        "permission-denied",
        "Enter your password again to delete your account.",
      );
    }

    const userRef = db.collection("users").doc(uid);
    const invitesRef = db.collection("groupInvites");

    try {
      const owned = await db
        .collection("groups")
        .where("ownerUid", "==", uid)
        .limit(1)
        .get();

      if (!owned.empty) {
        throw new HttpsError(
          "failed-precondition",
          "Transfer or delete the groups you own first.",
        );
      }

      const memberships = await userRef.collection("groupMemberships").get();
      const used = await invitesRef.where("usedBy", "==", uid).get();
      const created = await invitesRef.where("createdBy", "==", uid).get();

      await deleteDocuments([
        ...memberships.docs.map(({id}) =>
          db.collection("groups").doc(id).collection("members").doc(uid),
        ),
        ...used.docs.map((invite) => invite.ref),
        ...created.docs.map((invite) => invite.ref),
      ]);
      await db.recursiveDelete(userRef);
      await getAuth().deleteUser(uid);
    } catch (error) {
      if (error instanceof HttpsError) {
        throw error;
      }

      logger.error("deleteAccount failed", {error});

      throw new HttpsError(
        "internal",
        "Your account could not be fully deleted. Please try again.",
      );
    }

    // Another signed-in device keeps access for up to an hour. This stops it
    // from creating the profile again.
    try {
      await db.collection("deletedAccounts").doc(uid).set({
        deletedAt: FieldValue.serverTimestamp(),
      });
    } catch (error) {
      logger.error("deleteAccount could not record the deletion", {error});
    }

    return {status: "deleted"};
  },
);
