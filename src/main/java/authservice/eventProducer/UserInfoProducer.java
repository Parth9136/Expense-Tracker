package authservice.eventProducer;

import authservice.model.UserInfoDto;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.kafka.core.KafkaTemplate;
import org.springframework.stereotype.Service;

@Service
public class UserInfoProducer {

    private final KafkaTemplate<String, UserInfoDto> kafkaTemplate;

    @Value("${spring.kafka.topic.name}")
    private String topicName;

    @Autowired
    UserInfoProducer(KafkaTemplate<String, UserInfoDto> kafkaTemplate) {
        this.kafkaTemplate = kafkaTemplate;
    }

    public void sendEventToKafka(UserInfoDto userInfoDto) {
        kafkaTemplate.send(topicName, userInfoDto.getUserId(), userInfoDto)
                .whenComplete((result, ex) -> {
                    if (ex != null) {
                        System.err.println("Kafka publish failed: " + ex.getMessage());
                    } else {
                        System.out.println("Published user event to topic " + topicName
                                + " with key " + userInfoDto.getUserId()
                                + " at offset " + result.getRecordMetadata().offset());
                    }
                });
    }
}