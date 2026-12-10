-module(rb_auth).

-export([
    issue_token/1,
    verify_token/1,
    require_user/1,
    login/1
]).

issue_token(#{id := Id, email := Email}) ->
    Now = rb_util:now_seconds(),
    Exp = Now + rb_config:jwt_ttl(),
    Claims = #{
        <<"id">> => Id,
        <<"email">> => Email,
        <<"iat">> => Now,
        <<"exp">> => Exp
    },
    JWK = jose_jwk:from_oct(rb_config:jwt_secret()),
    JWS = #{<<"alg">> => <<"HS256">>},
    Signed = jose_jwt:sign(JWK, JWS, Claims),
    {_Meta, Token} = jose_jws:compact(Signed),
    Token.

verify_token(Token) when is_binary(Token) ->
    try
        JWK = jose_jwk:from_oct(rb_config:jwt_secret()),
        case jose_jwt:verify(JWK, Token) of
            {true, Jwt, _JWS} ->
                {_Meta, Claims} = jose_jwt:to_map(Jwt),
                Now = rb_util:now_seconds(),
                Exp = maps:get(<<"exp">>, Claims, 0),
                case Now =< Exp of
                    true ->
                        {ok, #{
                            id => maps:get(<<"id">>, Claims),
                            email => maps:get(<<"email">>, Claims)
                        }};
                    false ->
                        {error, expired}
                end;
            {false, _, _} ->
                {error, invalid}
        end
    catch
        _:_ -> {error, invalid}
    end;
verify_token(_) ->
    {error, invalid}.

require_user(Req) ->
    case cowboy_req:header(<<"authorization">>, Req) of
        undefined ->
            {error, no_token};
        AuthHeader ->
            case binary:split(AuthHeader, <<" ">>) of
                [<<"Bearer">>, Token] ->
                    verify_token(Token);
                _ ->
                    {error, invalid}
            end
    end.

login(Body) ->
    Email = rb_util:get(Body, email),
    Password = rb_util:get(Body, password),
    case rb_db:query("SELECT id, name, email, password FROM users WHERE email = ? LIMIT 1", [Email]) of
        {ok, [User]} ->
            Hash = maps:get(password, User),
            case rb_util:check_password(Password, Hash) of
                true ->
                    Public = #{
                        id => maps:get(id, User),
                        name => maps:get(name, User),
                        email => maps:get(email, User)
                    },
                    Token = issue_token(Public),
                    {ok, #{token => Token, user => Public}};
                false ->
                    {error, invalid_credentials}
            end;
        {ok, []} ->
            {error, invalid_credentials};
        {error, Reason} ->
            {error, Reason}
    end.
