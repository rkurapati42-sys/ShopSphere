package com.shopsphere.product.outbox;

import jakarta.persistence.Column;
import jakarta.persistence.Entity;
import jakarta.persistence.Id;
import jakarta.persistence.Index;
import jakarta.persistence.Table;
import java.time.Instant;
import java.util.UUID;

@Entity
@Table(name = "product_event_outbox", indexes = @Index(name = "idx_product_event_outbox_pending", columnList = "published_at,next_attempt_at,created_at"))
public class ProductEventOutbox {
    @Id
    @Column(nullable = false, updatable = false)
    private UUID eventId;

    @Column(nullable = false, columnDefinition = "text")
    private String payload;

    @Column(nullable = false, length = 120)
    private String routingKey;

    @Column(nullable = false)
    @Column(name = "created_at", nullable = false)
    private Instant createdAt;

    @Column(name = "published_at")
    private Instant publishedAt;

    @Column(name = "next_attempt_at")
    private Instant nextAttemptAt;

    @Column(nullable = false)
    private int attempts;

    @Column(length = 1000)
    private String lastError;

    protected ProductEventOutbox() {}

    public ProductEventOutbox(UUID eventId, String payload, String routingKey, Instant createdAt) {
        this.eventId = eventId;
        this.payload = payload;
        this.routingKey = routingKey;
        this.createdAt = createdAt;
        this.attempts = 0;
    }

    public UUID getEventId() { return eventId; }
    public String getPayload() { return payload; }
    public String getRoutingKey() { return routingKey; }
    public int getAttempts() { return attempts; }

    public void markPublished(Instant at) {
        this.publishedAt = at;
        this.nextAttemptAt = null;
        this.lastError = null;
    }

    public void markFailed(String error, Instant at) {
        attempts++;
        long delaySeconds = Math.min(300L, 1L << Math.min(attempts, 8));
        this.nextAttemptAt = at.plusSeconds(delaySeconds);
        String message = error == null ? "Unknown publisher failure" : error;
        this.lastError = message.length() > 1000 ? message.substring(0, 1000) : message;
    }
}
