//package authservice.service;
//
//import authservice.eventProducer.UserInfoProducer;
//import lombok.AllArgsConstructor;
//import lombok.Data;
//import authservice.entities.UserInfo;
//import authservice.model.UserInfoDto;
//import authservice.repository.UserRepository;
//import org.springframework.beans.factory.annotation.Autowired;
//import org.springframework.security.core.annotation.AuthenticationPrincipal;
//import org.springframework.security.core.userdetails.UserDetails;
//import org.springframework.security.core.userdetails.UserDetailsService;
//import org.springframework.security.core.userdetails.UsernameNotFoundException;
//import org.springframework.security.crypto.password.PasswordEncoder;
//import org.springframework.stereotype.Component;
//
//import java.util.HashSet;
//import java.util.Objects;
//import java.util.UUID;
//
//@Component
//@AllArgsConstructor
//@Data
//public class UserDetailsServiceImpl implements UserDetailsService {
//
//    @Autowired
//    private final UserRepository userRepository;
//
//    @Autowired
//    private final PasswordEncoder passwordEncoder;
//
//    @Autowired
//    private final UserInfoProducer userInfoProducer;
//
//    @Override
//    public UserDetails loadUserByUsername(String username) throws UsernameNotFoundException {
//
//        UserInfo user = userRepository.findByUsername(username);
//        if (user == null) {
//            throw new UsernameNotFoundException("could not find user");
//        }
//        return new CustomUserDetails(user);
//    }
//
//    public UserInfo checkIfUserAlreadyExists(UserInfoDto userInfoDto) {
//        return userRepository.findByUsername(userInfoDto.getUsername());
//    }
//
//    public Boolean signupUser(UserInfoDto userInfoDto) {
//        if (Objects.nonNull(checkIfUserAlreadyExists(userInfoDto))) {
//            return false;
//        }
//        String encodedPassword = passwordEncoder.encode(userInfoDto.getPassword());
//        String userId = UUID.randomUUID().toString();
//        userRepository.save(new UserInfo(userId, userInfoDto.getUsername(), encodedPassword, new HashSet<>()));
//
//        //pushEventToQueue
//        userInfoProducer.sendEventToKafka(userInfoDto);
//        return true;
//    }
//}


package authservice.service;

import authservice.eventProducer.UserInfoProducer;
import lombok.AllArgsConstructor;
import lombok.Data;
import authservice.entities.UserInfo;
import authservice.model.UserInfoDto;
import authservice.repository.UserRepository;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.security.core.userdetails.UserDetails;
import org.springframework.security.core.userdetails.UserDetailsService;
import org.springframework.security.core.userdetails.UsernameNotFoundException;
import org.springframework.security.crypto.password.PasswordEncoder;
import org.springframework.stereotype.Component;

import java.util.HashSet;
import java.util.Objects;
import java.util.UUID;

@Component
@AllArgsConstructor
@Data
public class UserDetailsServiceImpl implements UserDetailsService {

    @Autowired
    private final UserRepository userRepository;

    @Autowired
    private final PasswordEncoder passwordEncoder;

    @Autowired
    private final UserInfoProducer userInfoProducer;

    @Override
    public UserDetails loadUserByUsername(String username) throws UsernameNotFoundException {

        UserInfo user = userRepository.findByUsername(username);
        if (user == null) {
            throw new UsernameNotFoundException("could not find user");
        }
        return new CustomUserDetails(user);
    }

    public UserInfo checkIfUserAlreadyExists(UserInfoDto userInfoDto) {
        return userRepository.findByUsername(userInfoDto.getUsername());
    }

    public Boolean signupUser(UserInfoDto userInfoDto) {
        if (Objects.nonNull(checkIfUserAlreadyExists(userInfoDto))) {
            return false;
        }
        String encodedPassword = passwordEncoder.encode(userInfoDto.getPassword());
        String userId = UUID.randomUUID().toString();
        userRepository.save(new UserInfo(userId, userInfoDto.getUsername(), encodedPassword, new HashSet<>()));

        userInfoDto.setUserId(userId);
        userInfoProducer.sendEventToKafka(userInfoDto);
        return true;
    }
}
