package authservice.event;

import com.fasterxml.jackson.annotation.JsonInclude;
import com.fasterxml.jackson.databind.PropertyNamingStrategies;
import com.fasterxml.jackson.databind.annotation.JsonNaming;
import lombok.AllArgsConstructor;
import lombok.Builder;
import lombok.Data;
import lombok.NoArgsConstructor;

import java.time.Instant;

/**
 * Public event contract published by auth-service. Never contains password/tokens.
 * Keep field names in sync with userService.dto.UserEvent.
 */
@Data
@NoArgsConstructor
@AllArgsConstructor
@Builder
@JsonInclude(JsonInclude.Include.NON_NULL)
@JsonNaming(PropertyNamingStrategies.SnakeCaseStrategy.class)
public class UserCreatedEvent {

    private String eventId;
    private Instant occurredAt;
    private String userId;
    private String username;
    private String firstName;
    private String lastName;
    private String email;
    private Long phoneNumber;
    private String profilePic;
}