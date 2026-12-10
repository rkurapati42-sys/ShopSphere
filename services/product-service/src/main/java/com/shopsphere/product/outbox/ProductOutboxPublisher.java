package com.shopsphere.product.outbox;

import java.nio.charset.StandardCharsets;
import java.time.Instant;
import java.time.temporal.ChronoUnit;
import java.util.concurrent.TimeUnit;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.amqp.core.Message;
import org.springframework.amqp.core.MessageDeliveryMode;
import org.springframework.amqp.core.MessageProperties;
import org.springframework.amqp.rabbit.connection.CorrelationData;
import org.springframework.amqp.rabbit.core.RabbitTemplate;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.boot.autoconfigure.condition.ConditionalOnProperty;
import org.springframework.data.domain.PageRequest;
import org.springframework.scheduling.annotation.Scheduled;
import org.springframework.stereotype.Component;
import org.springframework.transaction.annotation.Transactional;

@Component
@ConditionalOnProperty(prefix = "shopsphere.messaging", name = "enabled", havingValue = "true", matchIfMissing = true)
public class ProductOutboxPublisher {
    private static final Logger log = LoggerFactory.getLogger(ProductOutboxPublisher.class);
    private final ProductEventOutboxRepository repository;
    private final RabbitTemplate rabbitTemplate;
    private final String exchange;

    public ProductOutboxPublisher(
            ProductEventOutboxRepository repository,
            RabbitTemplate rabbitTemplate,
            @Value("${shopsphere.messaging.exchange:shopsphere.events}") String exchange) {
        this.repository = repository;
        this.rabbitTemplate = rabbitTemplate;
        this.exchange = exchange;
    }

    @Scheduled(fixedDelayString = "${shopsphere.messaging.outbox.poll-interval-ms:2000}")
    @Transactional
    public void publishPending() {
        var pending = repository.lockPending(Instant.now(), PageRequest.of(0, 25));
        for (ProductEventOutbox event : pending) {
            try {
                CorrelationData correlation = new CorrelationData(event.getEventId().toString());
                MessageProperties properties = new MessageProperties();
                properties.setContentType(MessageProperties.CONTENT_TYPE_JSON);
                properties.setDeliveryMode(MessageDeliveryMode.PERSISTENT);
                properties.setMessageId(event.getEventId().toString());
                Message message = new Message(event.getPayload().getBytes(StandardCharsets.UTF_8), properties);

                rabbitTemplate.send(exchange, event.getRoutingKey(), message, correlation);
                var confirm = correlation.getFuture().get(10, TimeUnit.SECONDS);
                if (!confirm.isAck()) {
                    throw new IllegalStateException("RabbitMQ rejected publish: " + confirm.getReason());
                }
                if (correlation.getReturned() != null) {
                    throw new IllegalStateException("RabbitMQ returned an unroutable product event");
                }
                event.markPublished(Instant.now());
                log.info("Published Product outbox event {}", event.getEventId());
            } catch (Exception ex) {
                event.markFailed(ex.getMessage(), Instant.now());
                log.warn("Product outbox event {} will retry (attempt {}): {}",
                    event.getEventId(), event.getAttempts(), ex.getMessage());
                break;
            }
        }
        repository.deletePublishedBefore(Instant.now().minus(7, ChronoUnit.DAYS));
    }
}
