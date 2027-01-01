/**
 * Import function triggers from their respective submodules:
 *
 * import {onCall} from "firebase-functions/v2/https";
 * import {onDocumentWritten} from "firebase-functions/v2/firestore";
 *
 * See a full list of supported triggers at https://firebase.google.com/docs/functions
 */

import {initializeApp} from "firebase-admin/app";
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

          const group = await transaction.get(groupRef);
          const membership = await transaction.get(memberRef);

          if (!group.exists) {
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
              "The group owner cannot leave. Ownership transfer is not available yet.",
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
  field: "groupId" | "habitId" | "meetingId",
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

/** Runs a change to a group's content after confirming the caller owns it. */
async function runAsGroupOwner<T>(
  operation: string,
  uid: string,
  groupId: string,
  collection: "habits" | "meetings",
  change: (
    transaction: Transaction,
    collectionRef: CollectionReference,
  ) => Promise<T>,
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
          `Only the group owner can manage group ${collection}.`,
        );
      }

      return change(transaction, groupRef.collection(collection));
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
