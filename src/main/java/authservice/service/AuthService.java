package authservice.service;

import authservice.request.AuthRequestDTO;
import authservice.request.RefreshTokenRequestDTO;
import authservice.request.SignupRequest;
import authservice.response.JwtResponseDTO;

public interface AuthService {

    JwtResponseDTO signup(SignupRequest request);

    JwtResponseDTO login(AuthRequestDTO request);

    JwtResponseDTO refresh(RefreshTokenRequestDTO request);
}