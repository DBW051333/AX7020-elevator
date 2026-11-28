`timescale 1ns/1ps
module input_frontend #(
    parameter integer DEBOUNCE_TICKS=20,LONG_TICKS=3000
)(
    input logic clk,rst,tick,ghost,
    input logic [15:0] keys,
    input logic [6:0] hall_up,hall_down,
    input logic vio_alarm,
    output logic alarm,
    output logic [15:0] car_set,car_cancel,
    output wire [7:0] up_set,up_cancel,down_set,down_cancel,
    output wire [15:0] stable_keys
);
    logic [15:0] short_keys,long_keys,block_keys;
    wire [13:0] short_hall,long_hall,stable_hall;
    wire set_combo=stable_keys[3] && stable_keys[2]; // K4+K3
    wire clear_combo=stable_keys[1] && stable_keys[0]; // K2+K1
    wire [15:0] inhibit_keys={16{alarm|ghost}}|block_keys|
        (set_combo?16'h000c:16'h0000)|(clear_combo?16'h0003:16'h0000);
    always_ff @(posedge clk) begin
        if (rst) begin alarm<=0;block_keys<=0;end
        else begin
            if (vio_alarm || set_combo) alarm<=1;
            else if (clear_combo) alarm<=0;
            block_keys<=(block_keys & keys) |
                (set_combo?16'h000c:16'h0000)|(clear_combo?16'h0003:16'h0000);
        end
    end
    button_bank #(.N(16),.DEBOUNCE_TICKS(DEBOUNCE_TICKS),.LONG_TICKS(LONG_TICKS)) physical(
        .clk,.rst,.tick,.raw(keys),.inhibit(inhibit_keys),.stable(stable_keys),
        .short_event(short_keys),.long_event(long_keys));
    button_bank #(.N(14),.DEBOUNCE_TICKS(DEBOUNCE_TICKS),.LONG_TICKS(LONG_TICKS)) virtual_keys(
        .clk,.rst,.tick,.raw({hall_down,hall_up}),.inhibit({14{alarm}}),
        .stable(stable_hall),.short_event(short_hall),.long_event(long_hall));
    assign up_set={1'b0,short_hall[6:0]};
    assign up_cancel={1'b0,long_hall[6:0]};
    assign down_set={short_hall[13:7],1'b0};
    assign down_cancel={long_hall[13:7],1'b0};
    always_comb begin
        car_set=0;car_cancel=0;
        for (integer r=0;r<4;r=r+1) begin
            car_set[r*2]=short_keys[r*4+3];car_cancel[r*2]=long_keys[r*4+3];
            car_set[r*2+1]=short_keys[r*4+2];car_cancel[r*2+1]=long_keys[r*4+2];
            car_set[8+r*2]=short_keys[r*4+1];car_cancel[8+r*2]=long_keys[r*4+1];
            car_set[8+r*2+1]=short_keys[r*4];car_cancel[8+r*2+1]=long_keys[r*4];
        end
        if (alarm || ghost || set_combo || clear_combo) begin car_set=0;car_cancel=0;end
    end
endmodule
