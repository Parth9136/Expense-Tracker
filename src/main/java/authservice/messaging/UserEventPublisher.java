package authservice.messaging;

import authservice.event.UserCreatedEvent;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.kafka.core.KafkaTemplate;
import org.springframework.kafka.support.KafkaHeaders;
import org.springframework.messaging.Message;
import org.springframework.messaging.support.MessageBuilder;
import org.springframework.stereotype.Component;

/**
 * Kafka gateway. Only the service layer calls this component;
 * it never touches a repository.
 */
@Component
public class UserEventPublisher {

    private static final Logger log = LoggerFactory.getLogger(UserEventPublisher.class);

    private final KafkaTemplate<String, UserCreatedEvent> kafkaTemplate;
    private final String topic;

    public UserEventPublisher(
            KafkaTemplate<String, UserCreatedEvent> kafkaTemplate,
            @Value("${app.kafka.topic.user-created}") String topic) {
        this.kafkaTemplate = kafkaTemplate;
        this.topic = topic;
    }

    public void publishUserCreated(UserCreatedEvent event) {
        Message<UserCreatedEvent> message = MessageBuilder.withPayload(event)
                .setHeader(KafkaHeaders.TOPIC, topic)
                .setHeader(KafkaHeaders.KEY, event.getUserId())
                .setHeader("eventType", "USER_CREATED")
                .setHeader("eventVersion", "1")
                .build();

        kafkaTemplate.send(message).whenComplete((result, ex) -> {
            if (ex != null) {
                log.error("Failed to publish USER_CREATED for {}", event.getUserId(), ex);
            } else {
                log.info("Published USER_CREATED for {} to {} @{}", event.getUserId(),
                        result.getRecordMetadata().topic(), result.getRecordMetadata().offset());
            }
        });
    }
}