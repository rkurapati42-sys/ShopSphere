package com.shopsphere.product.outbox;

import org.springframework.amqp.core.TopicExchange;
import org.springframework.boot.autoconfigure.condition.ConditionalOnProperty;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;
import org.springframework.scheduling.annotation.EnableScheduling;

@Configuration
@EnableScheduling
@ConditionalOnProperty(prefix = "shopsphere.messaging", name = "enabled", havingValue = "true", matchIfMissing = true)
public class ProductMessagingConfiguration {
    @Bean
    TopicExchange productEventsExchange() {
        return new TopicExchange("shopsphere.events", true, false);
    }
}
