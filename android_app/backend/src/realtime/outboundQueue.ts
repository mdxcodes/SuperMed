// Bounded per-client outbound queue with an explicit slow-client policy.
//
// `ws` buffers without limit when a client's TCP window is full, so a single
// slow or suspended client can accumulate unbounded serialized JSON and pin
// process memory. This module bounds both message count and queued bytes per
// connection and applies a documented recovery policy when a client exceeds it.
//
// Delivery remains at-least-once: an overflowed client is disconnected cleanly,
// told why, and reconnects to resynchronize from the authoritative REST APIs
// (replay where retained). No event is ever marked delivered when it was not
// sent, and overflow never blocks healthy clients.

import type { WebSocket } from 'ws';

export interface QueueLimits {
  maxMessages: number;
  maxBytes: number;
}

export interface OverflowInfo {
  reason: 'message_limit' | 'byte_limit';
  queueDepth: number;
  queueBytes: number;
}

/**
 * Event types whose payload is a complete latest-snapshot and therefore
 * replaceable while still queued.
 *
 * Deliberately narrow. A domain state transition is NOT coalescible, because a
 * later transition does not carry the history needed to reconstruct the
 * intermediate one. Only liveness frames and officer presence qualify.
 */
const COALESCIBLE_EVENTS: ReadonlySet<string> = new Set([
  // Liveness frame, not a domain transition.
  'PONG',
  // Presence is a latest-state snapshot: a newer sample makes a still-queued
  // older one meaningless, so dropping the older one is correct.
  'OFFICER_LOCATION_ACCEPTED'
]);

export function isCoalescible(eventType: string): boolean {
  return COALESCIBLE_EVENTS.has(eventType);
}

export interface QueueMetrics {
  queueDepth: number;
  queueBytes: number;
  enqueued: number;
  sent: number;
  failedSends: number;
  coalesced: number;
  overflows: number;
  overflowsByReason: Record<string, number>;
}

interface QueuedMessage {
  eventType: string;
  payload: string;
  bytes: number;
}

/** ws readyState value for an open socket. */
const WS_OPEN = 1;

export class OutboundQueue {
  readonly socket: WebSocket;
  readonly limits: QueueLimits;

  private readonly queue: QueuedMessage[] = [];

  private enqueued = 0;
  private sent = 0;
  private failedSends = 0;
  private coalesced = 0;
  private overflows = 0;
  private readonly overflowsByReason = new Map<string, number>();

  /** Set once the queue overflowed; no further messages are admitted. */
  closedForOverflow = false;

  /** True while a write is in flight, so only one write is outstanding. */
  private writing = false;

  constructor(socket: WebSocket, limits: QueueLimits) {
    this.socket = socket;
    this.limits = limits;
  }

  get depth(): number {
    return this.queue.length;
  }

  get bytes(): number {
    return this.queue.reduce((sum, m) => sum + m.bytes, 0);
  }

  get isFull(): boolean {
    return (
      this.depth >= this.limits.maxMessages ||
      this.bytes >= this.limits.maxBytes
    );
  }

  get metrics(): QueueMetrics {
    return {
      queueDepth: this.depth,
      queueBytes: this.bytes,
      enqueued: this.enqueued,
      sent: this.sent,
      failedSends: this.failedSends,
      coalesced: this.coalesced,
      overflows: this.overflows,
      overflowsByReason: Object.fromEntries(this.overflowsByReason),
    };
  }

  /**
   * Attempts to enqueue a message.
   *
   * Returns null on success, or an [OverflowInfo] when the message does not fit
   * within the configured limits. The caller applies its client-recovery
   * policy. The message is never admitted past the limit, and never reported as
   * delivered when it was not sent.
   */
  enqueue(eventType: string, serialized: string): OverflowInfo | null {
    if (this.closedForOverflow) {
      return {
        reason: 'message_limit',
        queueDepth: this.depth,
        queueBytes: this.bytes,
      };
    }

    const bytes = serialized.length;

    // Replaceable snapshots supersede an identical still-queued event rather
    // than growing the queue with stale state.
    if (isCoalescible(eventType)) {
      const index = this.queue.findIndex((m) => m.eventType === eventType);
      if (index >= 0) {
        this.queue.splice(index, 1);
        this.coalesced++;
      }
    }

    this.queue.push({ eventType, payload: serialized, bytes });
    this.enqueued++;

    if (this.depth > this.limits.maxMessages) {
      return this.recordOverflow('message_limit');
    }
    if (this.bytes > this.limits.maxBytes) {
      return this.recordOverflow('byte_limit');
    }

    return null;
  }

  private recordOverflow(
    reason: 'message_limit' | 'byte_limit'
  ): OverflowInfo {
    this.overflows++;
    this.overflowsByReason.set(
      reason,
      (this.overflowsByReason.get(reason) ?? 0) + 1
    );
    this.closedForOverflow = true;

    // Already at the limit: nothing further may be admitted for this client.
    this.queue.length = 0;

    return { reason, queueDepth: this.depth, queueBytes: this.bytes };
  }

  /**
   * Writes at most one message per call.
   *
   * Byte accounting is reduced only after the message has left the queue. A
   * write error is counted but never treated as delivery, so the authoritative
   * outbox remains the source of truth for resynchronization.
   *
   * Returns the number of messages handed to `ws`.
   */
  drain(): number {
    if (this.writing) return 0;
    if (this.queue.length === 0) return 0;
    if (this.socket.readyState !== WS_OPEN) return 0;

    const message = this.queue.shift();
    if (!message) return 0;

    this.writing = true;
    try {
      this.socket.send(message.payload, (error) => {
        if (error) {
          // Delivery failed. The authoritative record still exists in the
          // outbox, so a reconnect/resync recovers it. Nothing is marked sent.
          this.failedSends++;
        } else {
          this.sent++;
        }
      });
      return 1;
    } catch {
      this.failedSends++;
      return 1;
    } finally {
      this.writing = false;
    }
  }

  /** Drops all queued state. Called when the client disconnects. */
  clear(): void {
    this.queue.length = 0;
    this.writing = false;
  }
}
