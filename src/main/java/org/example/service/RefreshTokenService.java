package org.example.service;

import org.example.entities.RefreshToken;
import org.example.entities.UserInfo;
import org.example.repository.RefreshTokenRepository;
import org.example.repository.UserRepository;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.stereotype.Service;

import java.time.Instant;
import java.util.Optional;
import java.util.UUID;

@Service
public class RefreshTokenService {

    private final RefreshTokenRepository refreshTokenRepository;
    private final UserRepository userRepository;
    private final long refreshTokenExpirationMs;

    public RefreshTokenService(
            RefreshTokenRepository refreshTokenRepository,
            UserRepository userRepository,
            @Value("${jwt.refresh-token-expiration-ms:600000}") long refreshTokenExpirationMs) {
        this.refreshTokenRepository = refreshTokenRepository;
        this.userRepository = userRepository;
        this.refreshTokenExpirationMs = refreshTokenExpirationMs;
    }

    public RefreshToken createRefreshToken(String username) {

        UserInfo userInfoExtracted =
                userRepository.findByUsername(username);

        if (userInfoExtracted == null) {
            throw new RuntimeException("User not found");
        }

        RefreshToken refreshToken = RefreshToken.builder()
                .userInfo(userInfoExtracted)
                .token(UUID.randomUUID().toString())
                .expiryDate(Instant.now().plusMillis(refreshTokenExpirationMs))
                .build();

        return refreshTokenRepository.save(refreshToken);
    }

    public RefreshToken verifyExpiration(RefreshToken token) {
        if (token.getExpiryDate().compareTo(Instant.now()) < 0) {
            refreshTokenRepository.delete(token);
            throw new RuntimeException(token.getToken() + " Refresh token is expired. Please make a new login!");
        }
        return token;
    }

    public Optional<RefreshToken> findByToken(String token) {
        return refreshTokenRepository.findByToken(token);
    }
}



//
//package org.example.service;
//
//import org.example.entities.RefreshToken;
//import org.example.entities.UserInfo;
//import org.example.repository.RefreshTokenRepository;
//import org.example.repository.UserRepository;
//import org.springframework.stereotype.Service;
//
//import java.time.Instant;
//import java.util.Optional;
//import java.util.UUID;
//
//@Service
//public class RefreshTokenService {
//
//    private final RefreshTokenRepository refreshTokenRepository;
//    private final UserRepository userRepository;
//
//    public RefreshTokenService(
//            RefreshTokenRepository refreshTokenRepository,
//            UserRepository userRepository) {
//        this.refreshTokenRepository = refreshTokenRepository;
//        this.userRepository = userRepository;
//    }
//
//    public RefreshToken createRefreshToken(String username) {
//
//        UserInfo userInfoExtracted =
//                userRepository.findByUsername(username);
//
//        if (userInfoExtracted == null) {
//            throw new RuntimeException("User not found");
//        }
//
//        RefreshToken refreshToken = RefreshToken.builder()
//                .userInfo(userInfoExtracted)
//                .token(UUID.randomUUID().toString())
//                .expiryDate(Instant.now().plusMillis(600000))
//                .build();
//
//        return refreshTokenRepository.save(refreshToken);
//    }
//
//    public RefreshToken verifyExpiration(RefreshToken token){
//        if(token.getExpiryDate().compareTo(Instant.now()) < 0){
//            refreshTokenRepository.delete(token);
//            throw new RuntimeException(token.getToken()+" Refresh token is expired. Please make a new login!");
//        }
//        return token;
//    }
//
//    public Optional<RefreshToken> findByToken(String token){
//        return refreshTokenRepository.findByToken(token);
//    }
//}
