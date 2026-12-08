package com.shopsphere.search.messaging;

import org.springframework.amqp.core.*;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;
import java.util.HashMap;
import java.util.Map;

@Configuration
public class RabbitTopology {
    public static final String EXCHANGE="shopsphere.events";
    public static final String QUEUE="search.product.events";
    public static final String DLX="shopsphere.dlx";
    public static final String DLQ="search.product.events.dlq";

    @Bean TopicExchange productEventsExchange(){return new TopicExchange(EXCHANGE,true,false);}
    @Bean DirectExchange deadLetterExchange(){return new DirectExchange(DLX,true,false);}
    @Bean Queue productEventsQueue(){
        Map<String,Object> args=new HashMap<>();
        args.put("x-dead-letter-exchange",DLX);
        args.put("x-dead-letter-routing-key",DLQ);
        return new Queue(QUEUE,true,false,false,args);
    }
    @Bean Queue productEventsDlq(){return QueueBuilder.durable(DLQ).build();}
    @Bean Binding productEventsBinding(){return BindingBuilder.bind(productEventsQueue()).to(productEventsExchange()).with("product.#");}
    @Bean Binding deadLetterBinding(){return BindingBuilder.bind(productEventsDlq()).to(deadLetterExchange()).with(DLQ);}
}