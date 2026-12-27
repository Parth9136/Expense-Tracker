package authservice.service.impl;

import authservice.entities.RefreshToken;
import authservice.entities.UserInfo;
import authservice.event.UserCreatedEvent;
import authservice.exception.ResourceNotFoundException;
import authservice.exception.UsernameAlreadyExistsException;
import authservice.messaging.UserEventPublisher;
import authservice.repository.UserRepository;
import authservice.request.AuthRequestDTO;
import authservice.request.RefreshTokenRequestDTO;
import authservice.request.SignupRequest;
import authservice.response.JwtResponseDTO;
import authservice.service.AuthService;
import authservice.service.CustomUserDetails;
import authservice.service.JwtService;
import authservice.service.RefreshTokenService;
import org.springframework.context.annotation.Lazy;
import org.springframework.security.authentication.AuthenticationManager;
import org.springframework.security.authentication.UsernamePasswordAuthenticationToken;
import org.springframework.security.core.userdetails.UserDetails;
import org.springframework.security.core.userdetails.UserDetailsService;
import org.springframework.security.core.userdetails.UsernameNotFoundException;
import org.springframework.security.crypto.password.PasswordEncoder;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.transaction.support.TransactionSynchronization;
import org.springframework.transaction.support.TransactionSynchronizationManager;

import java.time.Instant;
import java.util.HashSet;
import java.util.UUID;

/**
 * The ONLY class in auth-service that reads/writes UserRepository.
 * Controllers (and Spring Security's UserDetailsService contract) go through this service.
 * Kafka is published AFTER the DB transaction commits, so a rollback never emits a phantom event.
 */
@Service
public class AuthServiceImpl implements AuthService, UserDetailsService {

    private final UserRepository userRepository;
    private final PasswordEncoder passwordEncoder;
    private final RefreshTokenService refreshTokenService;
    private final JwtService jwtService;
    private final UserEventPublisher userEventPublisher;
    private final AuthenticationManager authenticationManager;

    public AuthServiceImpl(
            UserRepository userRepository,
            PasswordEncoder passwordEncoder,
            RefreshTokenService refreshTokenService,
            JwtService jwtService,
            UserEventPublisher userEventPublisher,
            @Lazy AuthenticationManager authenticationManager) {
        this.userRepository = userRepository;
        this.passwordEncoder = passwordEncoder;
        this.refreshTokenService = refreshTokenService;
        this.jwtService = jwtService;
        this.userEventPublisher = userEventPublisher;
        this.authenticationManager = authenticationManager;
    }

    @Override
    @Transactional
    public JwtResponseDTO signup(SignupRequest request) {
        if (userRepository.existsByUsername(request.getUsername())) {
            throw new UsernameAlreadyExistsException("Username already exists: " + request.getUsername());
        }

        String userId = UUID.randomUUID().toString();
        String encodedPassword = passwordEncoder.encode(request.getPassword());
        UserInfo saved = userRepository.save(
                new UserInfo(userId, request.getUsername(), encodedPassword, new HashSet<>()));

        publishAfterCommit(buildUserCreatedEvent(saved, request));

        RefreshToken refreshToken = refreshTokenService.createRefreshToken(saved);
        return JwtResponseDTO.builder()
                .userId(saved.getUserId())
                .accessToken(jwtService.GenerateToken(saved.getUsername()))
                .token(refreshToken.getToken())
                .build();
    }

    @Override
    public JwtResponseDTO login(AuthRequestDTO request) {
        // Verify username + BCrypt password via Spring Security's AuthenticationManager
        // -> DaoAuthenticationProvider -> this class's loadUserByUsername().
        // Wrong credentials throw BadCredentialsException -> GlobalExceptionHandler returns 401.
        authenticationManager.authenticate(
                new UsernamePasswordAuthenticationToken(request.getUsername(), request.getPassword()));

        UserInfo user = userRepository.findByUsername(request.getUsername())
                .orElseThrow(() -> new ResourceNotFoundException("User not found: " + request.getUsername()));
        RefreshToken refreshToken = refreshTokenService.createRefreshToken(user);
        return JwtResponseDTO.builder()
                .userId(user.getUserId())
                .accessToken(jwtService.GenerateToken(user.getUsername()))
                .token(refreshToken.getToken())
                .build();
    }

    @Override
    public JwtResponseDTO refresh(RefreshTokenRequestDTO request) {
        RefreshToken refreshToken = refreshTokenService.findByToken(request.getToken())
                .map(refreshTokenService::verifyExpiration)
                .orElseThrow(() -> new ResourceNotFoundException("Refresh token not found"));
        UserInfo user = refreshToken.getUserInfo();
        return JwtResponseDTO.builder()
                .userId(user.getUserId())
                .accessToken(jwtService.GenerateToken(user.getUsername()))
                .token(request.getToken())
                .build();
    }

    @Override
    @Transactional(readOnly = true)
    public UserDetails loadUserByUsername(String username) throws UsernameNotFoundException {
        return userRepository.findByUsername(username)
                .map(CustomUserDetails::new)
                .orElseThrow(() -> new UsernameNotFoundException("User not found: " + username));
    }

    private UserCreatedEvent buildUserCreatedEvent(UserInfo saved, SignupRequest request) {
        return UserCreatedEvent.builder()
                .eventId(UUID.randomUUID().toString())
                .occurredAt(Instant.now())
                .userId(saved.getUserId())
                .username(saved.getUsername())
                .firstName(request.getFirstName())
                .lastName(request.getLastName())
                .email(request.getEmail())
                .phoneNumber(request.getPhoneNumber())
                .profilePic(request.getProfilePic())
                .build();
    }

    /** Publish only after the DB transaction commits (no phantom events on rollback). */
    private void publishAfterCommit(UserCreatedEvent event) {
        TransactionSynchronizationManager.registerSynchronization(new TransactionSynchronization() {
            @Override
            public void afterCommit() {
                userEventPublisher.publishUserCreated(event);
            }
        });
    }
}