`timescale 1ns/1ps
module elevator_top #(
    parameter integer CLK_HZ=50000000,
    parameter integer DEBOUNCE_MS=20,LONG_MS=3000,
    parameter integer TRAVEL_MS=2000,OPEN_MS=500,HOLD_MS=1500,CLOSE_MS=500
)(
    input wire clk,
    input wire [3:0] key_col_n,
    inout wire [3:0] key_row_n,
    output wire [15:0] matrix_led,
    output wire [7:0] smg_digit,smg_segment,
    output wire pl_led1_n
);
    // Configuration-time initialization provides reset without an added user button.
    logic [15:0] startup=0;
    wire rst=!(&startup);
    always_ff @(posedge clk) if(rst) startup<=startup+1'b1;
    integer tick_count=0;
    wire tick=(tick_count==CLK_HZ/1000-1);
    always_ff @(posedge clk) if(rst || tick) tick_count<=0;else tick_count<=tick_count+1;
    wire [1:0] row_index;
    for(genvar r=0;r<4;r=r+1) begin: row_driver
        // Only drive the selected row low. Other rows float, avoiding opposing outputs.
        assign key_row_n[r]=rst?1'bz:((row_index==r)?1'b0:1'bz);
    end
    wire [15:0] keys,stable_keys,car_set,car_cancel,cars,ups,downs;
    wire ghost,alarm,vio_alarm;
    wire [6:0] hall_up,hall_down;
    wire [7:0] up_set,up_cancel,down_set,down_cancel;
    wire [5:0] floors,states;
    wire [3:0] directions;
    wire [15:0] car_served,up_served,down_served;
    keypad_scan #(.SLOT_CYCLES(CLK_HZ/4000)) scanner(.clk,.rst,.cols_n(key_col_n),.row_index,.keys,.ghost);
    input_frontend #(.DEBOUNCE_TICKS(DEBOUNCE_MS),.LONG_TICKS(LONG_MS)) inputs(
        .clk,.rst,.tick,.ghost,.keys,.hall_up,.hall_down,.vio_alarm,.alarm,
        .car_set,.car_cancel,.up_set,.up_cancel,.down_set,.down_cancel,.stable_keys);
    lift_system #(.TRAVEL_TICKS(TRAVEL_MS),.OPEN_TICKS(OPEN_MS),
        .HOLD_TICKS(HOLD_MS),.CLOSE_TICKS(CLOSE_MS)) controller(
        .clk,.rst,.tick,.alarm,.car_set,.car_cancel,.up_set,.up_cancel,.down_set,.down_cancel,
        .floors,.directions,.states,.cars,.ups,.downs,.car_served,.up_served,.down_served);
    lift_display #(.DIGIT_CYCLES(CLK_HZ/4000),.BLINK_CYCLES(CLK_HZ/2),
        .PWM_CYCLES(CLK_HZ/1000),.DIM_CYCLES(CLK_HZ/8000)) display_unit(
        .clk,.rst,.alarm,.floors,.states,.directions,.pending_stops(cars|ups|downs),
        .leds(matrix_led),.digit(smg_digit),.segments(smg_segment));
    assign pl_led1_n=~alarm;
    // All cancellation uses these same held button levels; no cancellation probes.
    lift_vio vio(
        .clk,
        .probe_out0(hall_up),.probe_out1(hall_down),.probe_out2(vio_alarm),
        .probe_in0({alarm,ghost}),.probe_in1(floors),.probe_in2(directions),.probe_in3(states),
        .probe_in4(cars),.probe_in5(ups),.probe_in6(downs),.probe_in7(stable_keys));
endmodule
