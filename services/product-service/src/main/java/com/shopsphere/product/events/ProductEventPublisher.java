package com.shopsphere.product.events;

import tools.jackson.databind.json.JsonMapper;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.amqp.core.Message;
import org.springframework.amqp.core.MessageDeliveryMode;
import org.springframework.amqp.core.MessageProperties;
import org.springframework.amqp.rabbit.core.RabbitTemplate;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.boot.autoconfigure.condition.ConditionalOnProperty;
import org.springframework.stereotype.Component;
import org.springframework.transaction.event.TransactionPhase;
import org.springframework.transaction.event.TransactionalEventListener;

@Component
@ConditionalOnProperty(prefix = "shopsphere.messaging", name = "enabled", havingValue = "true", matchIfMissing = true)
public class ProductEventPublisher {
    private static final Logger log = LoggerFactory.getLogger(ProductEventPublisher.class);
    private final RabbitTemplate rabbitTemplate;
    private final JsonMapper mapper;
    private final String exchange;

    public ProductEventPublisher(RabbitTemplate rabbitTemplate, JsonMapper mapper,
            @Value("${shopsphere.messaging.exchange:shopsphere.events}") String exchange) {
        this.rabbitTemplate = rabbitTemplate;
        this.mapper = mapper;
        this.exchange = exchange;
    }

    @TransactionalEventListener(phase = TransactionPhase.AFTER_COMMIT)
    public void publish(ProductEvent event) {
        try {
            MessageProperties properties = new MessageProperties();
            properties.setContentType(MessageProperties.CONTENT_TYPE_JSON);
            properties.setDeliveryMode(MessageDeliveryMode.PERSISTENT);
            Message message = new Message(mapper.writeValueAsBytes(event), properties);
            rabbitTemplate.send(exchange, "product." + event.eventType().toLowerCase(), message);
            log.info("Published product event {} for product {}", event.eventType(), event.productId());
        } catch (Exception ex) {
            log.error("Could not publish product event {} for product {}. An outbox is required for guaranteed recovery.",
                event.eventType(), event.productId(), ex);
        }
    }
}
