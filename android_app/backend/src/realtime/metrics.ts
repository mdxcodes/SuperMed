// Lightweight realtime metrics.
//
// Purpose-built, in-process counters exposed for operational diagnosis. No new
// observability platform, no patient details, no authorization tokens.
//
// IMPORTANT: every counter in `RealtimeProcessMetrics` is PROCESS-LOCAL and
// RESETS when the process restarts. They are never presented as durable totals.
// Database-derived values are computed separately by the admin endpoint.

export interface RealtimeProcessMetrics {
  totalConnections: number;
  connectionFailures: number;
  authAttempts: number;
  authSuccesses: number;
  authFailures: number;
  disconnects: number;
  reconnects: number;
  heartbeatTimeouts: number;
  queueOverflowDisconnects: number;
  coalescedEvents: number;
  replayRequests: number;
  replayedEvents: number;
  resyncRequests: number;
  publishFailures: number;
  subscriptionAuthFailures: number;
  invalidEventHandles: number;
  activeConnections: number;
  authenticatedConnections: number;
  totalQueueDepth: number;
  totalQueuedBytes: number;
  queueHighWaterMessages: number;
  queueHighWaterBytes: number;
}

class MetricsCollector {
  private counters: Record<string, number> = {
    authAttempts: 0,
    authSuccesses: 0,
    disconnects: 0,
    totalConnections: 0,
    connectionFailures: 0,
    authFailures: 0,
    reconnects: 0,
    heartbeatTimeouts: 0,
    queueOverflowDisconnects: 0,
    coalescedEvents: 0,
    replayRequests: 0,
    replayedEvents: 0,
    resyncRequests: 0,
    publishFailures: 0,
    subscriptionAuthFailures: 0,
    invalidEventHandles: 0,
  };

  private gauges: Record<string, number> = {
    activeConnections: 0,
    authenticatedConnections: 0,
    totalQueueDepth: 0,
    totalQueuedBytes: 0,
  };

  /** High-water marks track the worst observed queue usage this process saw. */
  private highWater: Record<string, number> = {
    queueHighWaterMessages: 0,
    queueHighWaterBytes: 0,
  };

  /** Overflow counts broken down by which limit was hit. */
  private readonly overflowReasons = new Map<string, number>();

  /** Set once at startup so the snapshot can report collection scope. */
  private startedAt = Date.now();

  increment(name: string, amount = 1): void {
    this.counters[name] = (this.counters[name] ?? 0) + amount;
  }

  /** Records a queue overflow by its limiting reason. */
  recordOverflow(reason: string): void {
    this.overflowReasons.set(reason, (this.overflowReasons.get(reason) ?? 0) + 1);
  }

  decrement(name: string, amount = 1): void {
    this.counters[name] = (this.counters[name] ?? 0) - amount;
  }

  setGauge(name: string, value: number): void {
    this.gauges[name] = value;

    if (name === 'totalQueueDepth') {
      this.highWater.queueHighWaterMessages = Math.max(
        this.highWater.queueHighWaterMessages,
        value
      );
    }
    if (name === 'totalQueuedBytes') {
      this.highWater.queueHighWaterBytes = Math.max(
        this.highWater.queueHighWaterBytes,
        value
      );
    }
  }

  get(name: string): number {
    return this.counters[name] ?? this.gauges[name] ?? this.highWater[name] ?? 0;
  }

  snapshot(): RealtimeProcessMetrics {
    return {
      authAttempts: this.counters.authAttempts ?? 0,
      authSuccesses: this.counters.authSuccesses ?? 0,
      disconnects: this.counters.disconnects ?? 0,
      totalConnections: this.counters.totalConnections ?? 0,
      connectionFailures: this.counters.connectionFailures ?? 0,
      authFailures: this.counters.authFailures ?? 0,
      reconnects: this.counters.reconnects ?? 0,
      heartbeatTimeouts: this.counters.heartbeatTimeouts ?? 0,
      queueOverflowDisconnects: this.counters.queueOverflowDisconnects ?? 0,
      coalescedEvents: this.counters.coalescedEvents ?? 0,
      replayRequests: this.counters.replayRequests ?? 0,
      replayedEvents: this.counters.replayedEvents ?? 0,
      resyncRequests: this.counters.resyncRequests ?? 0,
      publishFailures: this.counters.publishFailures ?? 0,
      subscriptionAuthFailures: this.counters.subscriptionAuthFailures ?? 0,
      invalidEventHandles: this.counters.invalidEventHandles ?? 0,
      activeConnections: this.gauges.activeConnections ?? 0,
      authenticatedConnections: this.gauges.authenticatedConnections ?? 0,
      totalQueueDepth: this.gauges.totalQueueDepth ?? 0,
      totalQueuedBytes: this.gauges.totalQueuedBytes ?? 0,
      queueHighWaterMessages: this.highWater.queueHighWaterMessages ?? 0,
      queueHighWaterBytes: this.highWater.queueHighWaterBytes ?? 0,
    };
  }

  /** Process uptime in seconds, for runtime metadata. */
  uptimeSeconds(): number {
    return Math.floor((Date.now() - this.startedAt) / 1000);
  }

  /** ISO timestamp when this process began collecting metrics. */
  collectedSinceIso(): string {
    return new Date(this.startedAt).toISOString();
  }

  /** Overflow counts by reason, for the metrics endpoint. */
  overflowsByReason(): Record<string, number> {
    return Object.fromEntries(this.overflowReasons);
  }

  reset(): void {
    for (const key of Object.keys(this.counters)) {
      this.counters[key] = 0;
    }
    this.overflowReasons.clear();
  }
}

export const realtimeMetrics = new MetricsCollector();
