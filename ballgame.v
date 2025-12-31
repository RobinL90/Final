`timescale 1ns/1ns

module f_proj(
   input wire vga_clk,
   input wire sys_rst,       // active-low reset
   input wire up,
   input wire down,          // key 'd' in the provided simulator
   input wire left,          // key 'f'
   input wire right,         // key 'g'
   input wire reset_key,     // optional (not required by spec)
   input wire [9:0] pix_x,
   input wire [9:0] pix_y,
   output reg [15:0] pix_data
);

// Screen
localparam H_VALID = 640;
localparam V_VALID = 480;

// Gameplay parameters
localparam PADDLE_W = 120;
localparam PADDLE_H = 10;
localparam PADDLE_Y = 440;
localparam PADDLE_SPEED = 10;

localparam BALL_R = 6;
// VGA coordinates: Y increases downward, so a positive VY moves down.
localparam signed [5:0] BALL_VY_INIT = 6'sd3;
localparam signed [5:0] BALL_VX_INIT = 6'sd2;

localparam BRICK_ROWS = 6;
localparam BRICK_COLS = 10;
localparam BRICK_W = 60;
localparam BRICK_H = 20;
localparam BRICK_X0 = 10;
localparam BRICK_Y0 = 40;
localparam BRICK_X_STEP = 62;
localparam BRICK_Y_STEP = 24;
localparam BRICK_COUNT = BRICK_ROWS * BRICK_COLS;

// Colors (RGB565)
localparam BLACK  = 16'h0000;
localparam WHITE  = 16'hFFFF;
localparam RED    = 16'hF800;
localparam GREEN  = 16'h07E0;
localparam BLUE   = 16'h001F;
localparam YELLOW = 16'hFFE0;
localparam CYAN   = 16'h07FF;
localparam ORANGE = 16'hFC00;

// States
localparam [2:0] ST_START = 3'd0;
localparam [2:0] ST_READY = 3'd1;
localparam [2:0] ST_PLAY  = 3'd2;
localparam [2:0] ST_WIN   = 3'd3;
localparam [2:0] ST_LOSE  = 3'd4;

reg [2:0] game_state;
reg [1:0] lives;
reg [1:0] level;
reg [15:0] score;

reg [9:0] paddle_x;
reg [9:0] ball_x;
reg [9:0] ball_y;
reg ball_active;
reg signed [5:0] ball_vx;
reg signed [5:0] ball_vy;

reg [BRICK_COUNT-1:0] bricks;

// 25MHz pixel clock -> faster game tick for simulation
// 25_000_000 / 125_000 = 200 Hz
localparam [19:0] TICK_BASE = 20'd125_000;
reg [19:0] tick_cnt;
wire [19:0] tick_max = (level == 2'd1) ? TICK_BASE :
                       (level == 2'd2) ? (TICK_BASE - (TICK_BASE >> 2)) :
                       (level == 2'd3) ? (TICK_BASE - (TICK_BASE >> 1)) :
                                          (TICK_BASE - (TICK_BASE >> 1));
wire game_tick = (tick_cnt == tick_max);

// "D" detection (latch short presses so we don't miss them between game ticks)
reg down_prev_clk;
reg down_latched;
wire down_fall = (down_prev_clk == 1'b1) && (down == 1'b0);
wire down_event = down_latched || down_fall;

// Row color / score
function [15:0] brick_color;
    input integer row;
    begin
        brick_color = WHITE;
    end
endfunction

function [15:0] row_score;
    input integer row;
    begin
        case(row)
            0: row_score = 16'd30;
            1: row_score = 16'd25;
            2: row_score = 16'd20;
            3: row_score = 16'd15;
            4: row_score = 16'd10;
            default: row_score = 16'd5;
        endcase
    end
endfunction

// 8x8 font (subset)
function [7:0] font8x8;
    input [7:0] ch;
    input [2:0] row;
    begin
        font8x8 = 8'h00;
        case (ch)
            " ": font8x8 = 8'h00;
            "A": case(row) 0:font8x8=8'h18;1:font8x8=8'h24;2:font8x8=8'h42;3:font8x8=8'h7E;4:font8x8=8'h42;5:font8x8=8'h42;6:font8x8=8'h42;default:font8x8=8'h00; endcase
            "B": case(row) 0:font8x8=8'h7C;1:font8x8=8'h42;2:font8x8=8'h42;3:font8x8=8'h7C;4:font8x8=8'h42;5:font8x8=8'h42;6:font8x8=8'h7C;default:font8x8=8'h00; endcase
            "D": case(row) 0:font8x8=8'h78;1:font8x8=8'h44;2:font8x8=8'h42;3:font8x8=8'h42;4:font8x8=8'h42;5:font8x8=8'h44;6:font8x8=8'h78;default:font8x8=8'h00; endcase
            "E": case(row) 0:font8x8=8'h7E;1:font8x8=8'h40;2:font8x8=8'h40;3:font8x8=8'h7C;4:font8x8=8'h40;5:font8x8=8'h40;6:font8x8=8'h7E;default:font8x8=8'h00; endcase
            "G": case(row) 0:font8x8=8'h3C;1:font8x8=8'h42;2:font8x8=8'h40;3:font8x8=8'h4E;4:font8x8=8'h42;5:font8x8=8'h42;6:font8x8=8'h3C;default:font8x8=8'h00; endcase
            "I": case(row) 0:font8x8=8'h7E;1:font8x8=8'h18;2:font8x8=8'h18;3:font8x8=8'h18;4:font8x8=8'h18;5:font8x8=8'h18;6:font8x8=8'h7E;default:font8x8=8'h00; endcase
            "K": case(row) 0:font8x8=8'h42;1:font8x8=8'h44;2:font8x8=8'h48;3:font8x8=8'h70;4:font8x8=8'h48;5:font8x8=8'h44;6:font8x8=8'h42;default:font8x8=8'h00; endcase
            "M": case(row) 0:font8x8=8'h42;1:font8x8=8'h66;2:font8x8=8'h5A;3:font8x8=8'h42;4:font8x8=8'h42;5:font8x8=8'h42;6:font8x8=8'h42;default:font8x8=8'h00; endcase
            "N": case(row) 0:font8x8=8'h42;1:font8x8=8'h62;2:font8x8=8'h52;3:font8x8=8'h4A;4:font8x8=8'h46;5:font8x8=8'h42;6:font8x8=8'h42;default:font8x8=8'h00; endcase
            "O": case(row) 0:font8x8=8'h3C;1:font8x8=8'h42;2:font8x8=8'h42;3:font8x8=8'h42;4:font8x8=8'h42;5:font8x8=8'h42;6:font8x8=8'h3C;default:font8x8=8'h00; endcase
            "P": case(row) 0:font8x8=8'h7C;1:font8x8=8'h42;2:font8x8=8'h42;3:font8x8=8'h7C;4:font8x8=8'h40;5:font8x8=8'h40;6:font8x8=8'h40;default:font8x8=8'h00; endcase
            "R": case(row) 0:font8x8=8'h7C;1:font8x8=8'h42;2:font8x8=8'h42;3:font8x8=8'h7C;4:font8x8=8'h48;5:font8x8=8'h44;6:font8x8=8'h42;default:font8x8=8'h00; endcase
            "S": case(row) 0:font8x8=8'h3C;1:font8x8=8'h42;2:font8x8=8'h40;3:font8x8=8'h3C;4:font8x8=8'h02;5:font8x8=8'h42;6:font8x8=8'h3C;default:font8x8=8'h00; endcase
            "T": case(row) 0:font8x8=8'h7E;1:font8x8=8'h18;2:font8x8=8'h18;3:font8x8=8'h18;4:font8x8=8'h18;5:font8x8=8'h18;6:font8x8=8'h18;default:font8x8=8'h00; endcase
            "U": case(row) 0:font8x8=8'h42;1:font8x8=8'h42;2:font8x8=8'h42;3:font8x8=8'h42;4:font8x8=8'h42;5:font8x8=8'h42;6:font8x8=8'h3C;default:font8x8=8'h00; endcase
            "V": case(row) 0:font8x8=8'h42;1:font8x8=8'h42;2:font8x8=8'h42;3:font8x8=8'h42;4:font8x8=8'h42;5:font8x8=8'h24;6:font8x8=8'h18;default:font8x8=8'h00; endcase
            "W": case(row) 0:font8x8=8'h42;1:font8x8=8'h42;2:font8x8=8'h42;3:font8x8=8'h5A;4:font8x8=8'h5A;5:font8x8=8'h66;6:font8x8=8'h42;default:font8x8=8'h00; endcase
            "Y": case(row) 0:font8x8=8'h42;1:font8x8=8'h42;2:font8x8=8'h24;3:font8x8=8'h18;4:font8x8=8'h18;5:font8x8=8'h18;6:font8x8=8'h18;default:font8x8=8'h00; endcase
            "0": case(row) 0:font8x8=8'h3C;1:font8x8=8'h66;2:font8x8=8'h6E;3:font8x8=8'h76;4:font8x8=8'h66;5:font8x8=8'h66;6:font8x8=8'h3C;default:font8x8=8'h00; endcase
            "1": case(row) 0:font8x8=8'h18;1:font8x8=8'h38;2:font8x8=8'h18;3:font8x8=8'h18;4:font8x8=8'h18;5:font8x8=8'h18;6:font8x8=8'h3C;default:font8x8=8'h00; endcase
            "2": case(row) 0:font8x8=8'h3C;1:font8x8=8'h66;2:font8x8=8'h06;3:font8x8=8'h0C;4:font8x8=8'h18;5:font8x8=8'h30;6:font8x8=8'h7E;default:font8x8=8'h00; endcase
            "3": case(row) 0:font8x8=8'h3C;1:font8x8=8'h66;2:font8x8=8'h06;3:font8x8=8'h1C;4:font8x8=8'h06;5:font8x8=8'h66;6:font8x8=8'h3C;default:font8x8=8'h00; endcase
            "4": case(row) 0:font8x8=8'h0C;1:font8x8=8'h1C;2:font8x8=8'h2C;3:font8x8=8'h4C;4:font8x8=8'h7E;5:font8x8=8'h0C;6:font8x8=8'h0C;default:font8x8=8'h00; endcase
            "5": case(row) 0:font8x8=8'h7E;1:font8x8=8'h60;2:font8x8=8'h7C;3:font8x8=8'h06;4:font8x8=8'h06;5:font8x8=8'h66;6:font8x8=8'h3C;default:font8x8=8'h00; endcase
            "6": case(row) 0:font8x8=8'h1C;1:font8x8=8'h30;2:font8x8=8'h60;3:font8x8=8'h7C;4:font8x8=8'h66;5:font8x8=8'h66;6:font8x8=8'h3C;default:font8x8=8'h00; endcase
            "7": case(row) 0:font8x8=8'h7E;1:font8x8=8'h06;2:font8x8=8'h0C;3:font8x8=8'h18;4:font8x8=8'h30;5:font8x8=8'h30;6:font8x8=8'h30;default:font8x8=8'h00; endcase
            "8": case(row) 0:font8x8=8'h3C;1:font8x8=8'h66;2:font8x8=8'h66;3:font8x8=8'h3C;4:font8x8=8'h66;5:font8x8=8'h66;6:font8x8=8'h3C;default:font8x8=8'h00; endcase
            "9": case(row) 0:font8x8=8'h3C;1:font8x8=8'h66;2:font8x8=8'h66;3:font8x8=8'h3E;4:font8x8=8'h06;5:font8x8=8'h0C;6:font8x8=8'h38;default:font8x8=8'h00; endcase
            default: font8x8 = 8'h00;
        endcase
    end
endfunction

function [7:0] msg_char;
    input [2:0] msg_id;
    input [4:0] idx;
    begin
        msg_char = " ";
        case (msg_id)
            3'd0: begin // "BREAK OUT" (9)
                case(idx)
                    0: msg_char="B"; 1: msg_char="R"; 2: msg_char="E"; 3: msg_char="A"; 4: msg_char="K";
                    5: msg_char=" "; 6: msg_char="O"; 7: msg_char="U"; 8: msg_char="T";
                    default: msg_char=" ";
                endcase
            end
            3'd1: begin // "PRESS D TO START" (16)
                case(idx)
                    0:msg_char="P";1:msg_char="R";2:msg_char="E";3:msg_char="S";4:msg_char="S";
                    5:msg_char=" ";6:msg_char="D";7:msg_char=" ";8:msg_char="T";9:msg_char="O";
                    10:msg_char=" ";11:msg_char="S";12:msg_char="T";13:msg_char="A";14:msg_char="R";15:msg_char="T";
                    default: msg_char=" ";
                endcase
            end
            3'd2: begin // "YOU WIN" (7)
                case(idx)
                    0:msg_char="Y";1:msg_char="O";2:msg_char="U";3:msg_char=" ";4:msg_char="W";5:msg_char="I";6:msg_char="N";
                    default: msg_char=" ";
                endcase
            end
            3'd3: begin // "GAME OVER" (9)
                case(idx)
                    0:msg_char="G";1:msg_char="A";2:msg_char="M";3:msg_char="E";4:msg_char=" ";
                    5:msg_char="O";6:msg_char="V";7:msg_char="E";8:msg_char="R";
                    default: msg_char=" ";
                endcase
            end
            3'd4: begin // "PRESS D TO RESTART" (18)
                case(idx)
                    0:msg_char="P";1:msg_char="R";2:msg_char="E";3:msg_char="S";4:msg_char="S";
                    5:msg_char=" ";6:msg_char="D";7:msg_char=" ";8:msg_char="T";9:msg_char="O";
                    10:msg_char=" ";11:msg_char="R";12:msg_char="E";13:msg_char="S";14:msg_char="T";15:msg_char="A";16:msg_char="R";17:msg_char="T";
                    default: msg_char=" ";
                endcase
            end
            default: msg_char = " ";
        endcase
    end
endfunction

function [4:0] msg_len;
    input [2:0] msg_id;
    begin
        case(msg_id)
            3'd0: msg_len = 5'd9;
            3'd1: msg_len = 5'd16;
            3'd2: msg_len = 5'd7;
            3'd3: msg_len = 5'd9;
            3'd4: msg_len = 5'd18;
            default: msg_len = 5'd0;
        endcase
    end
endfunction

function text_pixel;
    input [9:0] x;
    input [9:0] y;
    input [9:0] x0;
    input [9:0] y0;
    input scale_shift; // 0=>1x, 1=>2x
    input [2:0] msg_id;
    reg [9:0] relx;
    reg [9:0] rely;
    reg [4:0] cidx;
    reg [2:0] row;
    reg [2:0] col;
    reg [7:0] ch;
    reg [7:0] bits;
    begin
        text_pixel = 1'b0;
        if(x >= x0 && y >= y0) begin
            relx = x - x0;
            rely = y - y0;

            if(scale_shift) begin
                if(relx < (msg_len(msg_id) << 4) && rely < 10'd16) begin
                    cidx = relx[9:4]; // /16
                    row = rely[3:1];   // /2
                    col = relx[3:1];   // /2 % 8
                    ch = msg_char(msg_id, cidx);
                    bits = font8x8(ch, row);
                    text_pixel = bits[7 - col];
                end
            end else begin
                if(relx < (msg_len(msg_id) << 3) && rely < 10'd8) begin
                    cidx = relx[9:3]; // /8
                    row = rely[2:0];
                    col = relx[2:0];
                    ch = msg_char(msg_id, cidx);
                    bits = font8x8(ch, row);
                    text_pixel = bits[7 - col];
                end
            end
        end
    end
endfunction

task init_level;
    input [1:0] new_level;
    begin
        level <= new_level;
        paddle_x <= (H_VALID - PADDLE_W) / 2;
        ball_x <= H_VALID / 2;
        ball_y <= V_VALID / 2;
        ball_active <= 1'b0;
        ball_vx <= BALL_VX_INIT;
        ball_vy <= BALL_VY_INIT;
        bricks <= {BRICK_COUNT{1'b1}};
    end
endtask

// Game state machine / physics (tick-based)
always @(posedge vga_clk or negedge sys_rst) begin : GAME
    integer row;
    integer col;
    integer brick_x;
    integer brick_y;
    integer hit_row;
    integer hit_col;
    integer hit_found;
    integer hit_brick_x;
    integer hit_brick_y;
    integer ball_l;
    integer ball_r;
    integer ball_t;
    integer ball_b;
    integer paddle_c;
    integer offset;
    integer next_x;
    integer next_y;
    integer next_vx;
    integer next_vy;
    begin
        if(!sys_rst) begin
            game_state <= ST_START;
            lives <= 2'd1;
            score <= 16'd0;
            tick_cnt <= 20'd0;
            down_prev_clk <= 1'b1;
            down_latched <= 1'b0;
            init_level(2'd1);
        end else begin
            down_prev_clk <= down;
            if(down_fall) down_latched <= 1'b1;

            if(game_tick) tick_cnt <= 20'd0;
            else tick_cnt <= tick_cnt + 20'd1;

            if(game_tick) begin
                case(game_state)
                    ST_START: begin
                        if(down_event) begin
                            score <= 16'd0;
                            lives <= 2'd1;
                            init_level(2'd1);
                            game_state <= ST_READY;
                            down_latched <= 1'b0;
                        end
                    end

                    ST_READY: begin
                        if(!left && paddle_x > PADDLE_SPEED) paddle_x <= paddle_x - PADDLE_SPEED;
                        else if(!left) paddle_x <= 10'd0;

                        if(!right && paddle_x < (H_VALID - PADDLE_W - PADDLE_SPEED)) paddle_x <= paddle_x + PADDLE_SPEED;
                        else if(!right) paddle_x <= (H_VALID - PADDLE_W);

                        if(down_event || ((up == 1'b0) && !ball_active)) begin
                            ball_active <= 1'b1;
                            ball_vx <= BALL_VX_INIT;
                            ball_vy <= BALL_VY_INIT;
                            game_state <= ST_PLAY;
                            if(down_event) down_latched <= 1'b0;
                        end
                    end

                    ST_PLAY: begin
                        if(!left && paddle_x > PADDLE_SPEED) paddle_x <= paddle_x - PADDLE_SPEED;
                        else if(!left) paddle_x <= 10'd0;

                        if(!right && paddle_x < (H_VALID - PADDLE_W - PADDLE_SPEED)) paddle_x <= paddle_x + PADDLE_SPEED;
                        else if(!right) paddle_x <= (H_VALID - PADDLE_W);

                        if(ball_active) begin
                            // Predict next position to avoid "tunneling" through the paddle/walls
                            // IMPORTANT: cast to signed for correct negative velocity math
                            next_x = $signed({1'b0, ball_x}) + $signed(ball_vx);
                            next_y = $signed({1'b0, ball_y}) + $signed(ball_vy);
                            next_vx = ball_vx;
                            next_vy = ball_vy;

                            // Wall collisions
                            if(next_x <= BALL_R) begin
                                next_x = BALL_R;
                                if(next_vx < 0) next_vx = -next_vx;
                            end else if(next_x >= (H_VALID - BALL_R - 1)) begin
                                next_x = (H_VALID - BALL_R - 1);
                                if(next_vx > 0) next_vx = -next_vx;
                            end

                            if(next_y <= BALL_R) begin
                                next_y = BALL_R;
                                if(next_vy < 0) next_vy = -next_vy;
                            end

                            // Paddle collision (crossing check)
                            if(next_vy > 0 &&
                               // either crosses the paddle top this tick, or is already overlapping (prevents "no bounce" when stepping into paddle)
                               (((ball_y + BALL_R) <= PADDLE_Y && (next_y + BALL_R) >= PADDLE_Y) ||
                                ((ball_y + BALL_R) >= PADDLE_Y && (ball_y - BALL_R) <= (PADDLE_Y + PADDLE_H))) &&
                               (next_x + BALL_R) >= paddle_x &&
                               (next_x - BALL_R) <= (paddle_x + PADDLE_W)) begin
                                next_y = PADDLE_Y - BALL_R - 1;
                                if(next_vy > 0) next_vy = -next_vy;

                                paddle_c = paddle_x + (PADDLE_W/2);
                                offset = next_x - paddle_c;
                                if(offset < -40) next_vx = -3;
                                else if(offset < -20) next_vx = -2;
                                else if(offset < -8) next_vx = -1;
                                else if(offset <= 8) next_vx = 0;
                                else if(offset <= 20) next_vx = 1;
                                else if(offset <= 40) next_vx = 2;
                                else next_vx = 3;
                            end

                            hit_found = 0;
                            hit_row = 0;
                            hit_col = 0;
                            hit_brick_x = 0;
                            hit_brick_y = 0;
                            ball_l = next_x - BALL_R;
                            ball_r = next_x + BALL_R;
                            ball_t = next_y - BALL_R;
                            ball_b = next_y + BALL_R;

                            for(row = 0; row < BRICK_ROWS; row = row + 1) begin
                                for(col = 0; col < BRICK_COLS; col = col + 1) begin
                                    if(!hit_found && bricks[row*BRICK_COLS + col]) begin
                                        brick_x = BRICK_X0 + col * BRICK_X_STEP;
                                        brick_y = BRICK_Y0 + row * BRICK_Y_STEP;
                                        if(ball_r >= brick_x &&
                                           ball_l <= (brick_x + BRICK_W) &&
                                           ball_b >= brick_y &&
                                           ball_t <= (brick_y + BRICK_H)) begin
                                            hit_found = 1;
                                            hit_row = row;
                                            hit_col = col;
                                            hit_brick_x = brick_x;
                                            hit_brick_y = brick_y;
                                        end
                                    end
                                end
                            end

                            if(hit_found) begin
                                bricks[hit_row*BRICK_COLS + hit_col] <= 1'b0;
                                score <= score + row_score(hit_row);

                                // Simple bounce: reverse Y unless clearly hitting from side
                                if((next_x < hit_brick_x) || (next_x > (hit_brick_x + BRICK_W)))
                                    next_vx = -next_vx;
                                else
                                    next_vy = -next_vy;
                            end

                            // Bottom: lose life
                            if((next_y + BALL_R) >= (V_VALID - 1)) begin
                                if(lives > 0) lives <= lives - 1'b1;
                                ball_active <= 1'b0;
                                ball_x <= H_VALID / 2;
                                ball_y <= V_VALID / 2;
                                ball_vx <= BALL_VX_INIT;
                                ball_vy <= BALL_VY_INIT;

                                if(lives <= 1) game_state <= ST_LOSE;
                                else game_state <= ST_READY;
                            end else begin
                                // Commit motion for this tick
                                ball_x <= next_x[9:0];
                                ball_y <= next_y[9:0];
                                ball_vx <= next_vx;
                                ball_vy <= next_vy;
                            end

                            if(bricks == {BRICK_COUNT{1'b0}}) begin
                                game_state <= ST_WIN;
                                ball_active <= 1'b0;
                            end
                        end
                    end

                    ST_WIN: begin
                        if(down_event) begin
                            init_level(level + 1'b1);
                            game_state <= ST_READY;
                            down_latched <= 1'b0;
                        end
                    end

                    ST_LOSE: begin
                        if(down_event) begin
                            game_state <= ST_START;
                            score <= 16'd0;
                            lives <= 2'd1;
                            init_level(2'd1);
                            down_latched <= 1'b0;
                        end
                    end

                    default: game_state <= ST_START;
                endcase
            end
        end
    end
end

// Render
always @(*) begin : RENDER
    integer row;
    integer col;
    integer brick_x;
    integer brick_y;
    integer dx;
    integer dy;
    begin
        pix_data = BLACK;

        if(pix_x >= H_VALID || pix_y >= V_VALID) begin
            pix_data = BLACK;
        end else begin
            case(game_state)
                ST_START: begin
                    if(text_pixel(pix_x, pix_y, 10'd248, 10'd180, 1'b1, 3'd0))
                        pix_data = WHITE;
                    else if(text_pixel(pix_x, pix_y, 10'd256, 10'd240, 1'b0, 3'd1))
                        pix_data = WHITE;
                end

                ST_READY,
                ST_PLAY: begin
                    for(row = 0; row < BRICK_ROWS; row = row + 1) begin
                        for(col = 0; col < BRICK_COLS; col = col + 1) begin
                            if(bricks[row*BRICK_COLS + col]) begin
                                brick_x = BRICK_X0 + col * BRICK_X_STEP;
                                brick_y = BRICK_Y0 + row * BRICK_Y_STEP;
                                if(pix_x >= brick_x && pix_x < (brick_x + BRICK_W) &&
                                   pix_y >= brick_y && pix_y < (brick_y + BRICK_H)) begin
                                    pix_data = brick_color(row);
                                end
                            end
                        end
                    end

                    if(pix_x >= paddle_x && pix_x < (paddle_x + PADDLE_W) &&
                       pix_y >= PADDLE_Y && pix_y < (PADDLE_Y + PADDLE_H)) begin
                        pix_data = WHITE;
                    end

                    dx = $signed({1'b0, pix_x}) - $signed({1'b0, ball_x});
                    dy = $signed({1'b0, pix_y}) - $signed({1'b0, ball_y});
                    if((dx*dx + dy*dy) <= (BALL_R*BALL_R)) begin
                        pix_data = WHITE;
                    end

                    if(game_state == ST_READY) begin
                        if(text_pixel(pix_x, pix_y, 10'd256, 10'd260, 1'b0, 3'd1))
                            pix_data = WHITE;
                    end
                end

                ST_WIN: begin
                    if(text_pixel(pix_x, pix_y, 10'd272, 10'd200, 1'b1, 3'd2))
                        pix_data = GREEN;
                    else if(text_pixel(pix_x, pix_y, 10'd236, 10'd250, 1'b0, 3'd4))
                        pix_data = WHITE;
                end

                ST_LOSE: begin
                    if(text_pixel(pix_x, pix_y, 10'd248, 10'd200, 1'b1, 3'd3))
                        pix_data = RED;
                    else if(text_pixel(pix_x, pix_y, 10'd236, 10'd250, 1'b0, 3'd4))
                        pix_data = WHITE;
                end

                default: pix_data = BLACK;
            endcase
        end
    end
end

endmodule

// Quartus project expects top-level entity: ballgame
module ballgame(
    input wire clk, // 50MHz
    input wire reset, B2, B3, B4, B5,
    output wire h_sync,
    output wire v_sync,
    output wire [15:0] rgb,
    output wire led1,
    output wire led2,
    output wire led3,
    output wire led4,
    output wire led5
);

    // Generate 25MHz VGA clock from 50MHz input
    reg vga_clk;
    always @(posedge clk or negedge reset) begin
        if(!reset) vga_clk <= 1'b0;
        else vga_clk <= ~vga_clk;
    end

    // 640x480@60Hz timing (sync active-high)
    localparam LEFT_PORCH      = 48;
    localparam ACTIVE_WIDTH    = 640;
    localparam RIGHT_PORCH     = 16;
    localparam HORIZONTAL_SYNC = 96;
    localparam TOTAL_WIDTH     = 800;

    localparam TOP_PORCH       = 33;
    localparam ACTIVE_HEIGHT   = 480;
    localparam BOTTOM_PORCH    = 10;
    localparam VERTICAL_SYNC   = 2;
    localparam TOTAL_HEIGHT    = 525;

    localparam H_ACTIVE_START = HORIZONTAL_SYNC + LEFT_PORCH; // 144
    localparam V_ACTIVE_START = VERTICAL_SYNC + TOP_PORCH;    // 35

    reg [9:0] h_cnt;
    reg [9:0] v_cnt;
    reg [9:0] pix_x;
    reg [9:0] pix_y;
    wire active_video;

    always @(posedge vga_clk or negedge reset) begin
        if(!reset) begin
            h_cnt <= 10'd0;
            v_cnt <= 10'd0;
        end else begin
            if(h_cnt == TOTAL_WIDTH - 1) begin
                h_cnt <= 10'd0;
                if(v_cnt == TOTAL_HEIGHT - 1) v_cnt <= 10'd0;
                else v_cnt <= v_cnt + 10'd1;
            end else begin
                h_cnt <= h_cnt + 10'd1;
            end
        end
    end

    assign h_sync = (h_cnt < HORIZONTAL_SYNC);
    assign v_sync = (v_cnt < VERTICAL_SYNC);

    assign active_video =
        (h_cnt >= H_ACTIVE_START) && (h_cnt < H_ACTIVE_START + ACTIVE_WIDTH) &&
        (v_cnt >= V_ACTIVE_START) && (v_cnt < V_ACTIVE_START + ACTIVE_HEIGHT);

    always @(*) begin
        if(active_video) begin
            pix_x = h_cnt - H_ACTIVE_START;
            pix_y = v_cnt - V_ACTIVE_START;
        end else begin
            pix_x = 10'd0;
            pix_y = 10'd0;
        end
    end

    wire [15:0] pix_data;
    f_proj u_game(
        .vga_clk(vga_clk),
        .sys_rst(reset),
        .up(B2),
        .down(B3),
        .left(B4),
        .right(B5),
        .reset_key(B2),
        .pix_x(pix_x),
        .pix_y(pix_y),
        .pix_data(pix_data)
    );

    assign rgb = active_video ? pix_data : 16'h0000;

    // Key LEDs (active-low keys)
    assign led1 = reset;
    assign led2 = B2;
    assign led3 = B3;
    assign led4 = B4;
    assign led5 = B5;

endmodule
