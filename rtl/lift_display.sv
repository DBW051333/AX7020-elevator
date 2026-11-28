`timescale 1ns/1ps
module lift_display #(
    parameter integer DIGIT_CYCLES=12500, BLINK_CYCLES=25000000,
    parameter integer PWM_CYCLES=50000, DIM_CYCLES=6250
)(
    input logic clk,rst,alarm,
    input logic [5:0] floors,states,
    input logic [3:0] directions,
    input logic [15:0] pending_stops,
    output logic [15:0] leds,
    output logic [7:0] digit,segments // common anode: digit high, segment low
);
    integer scan_count,blink_count;
    logic [1:0] index;
    logic blink;
    logic [3:0] symbol;
    localparam integer PWM_BITS=(PWM_CYCLES>1)?$clog2(PWM_CYCLES):1;
    logic [PWM_BITS-1:0] pwm_count;
    function automatic [7:0] glyph(input logic [3:0] v);
        // bit order {dp,g,f,e,d,c,b,a}; 9=U, 10=d, 11=-, 12=E.
        case(v)
            1:glyph=8'hf9;2:glyph=8'ha4;3:glyph=8'hb0;4:glyph=8'h99;
            5:glyph=8'h92;6:glyph=8'h82;7:glyph=8'hf8;8:glyph=8'h80;
            9:glyph=8'hc1;10:glyph=8'ha1;11:glyph=8'hbf;12:glyph=8'h86;
            default:glyph=8'hff;
        endcase
    endfunction
    always_ff @(posedge clk) begin
        if(rst) begin scan_count<=0;blink_count<=0;index<=0;blink<=0;pwm_count<=0;end
        else begin
            if(scan_count>=DIGIT_CYCLES-1) begin scan_count<=0;index<=index+1'b1;end
            else scan_count<=scan_count+1;
            if(blink_count>=BLINK_CYCLES-1) begin blink_count<=0;blink<=~blink;end
            else blink_count<=blink_count+1;
            if(pwm_count>=PWM_CYCLES-1) pwm_count<=0;
            else pwm_count<=pwm_count+1'b1;
        end
    end
    always_comb begin
        leds=0;
        if(alarm) leds=16'hffff;
        else begin
            if(!rst && pwm_count<DIM_CYCLES) leds={pending_stops[7:0],pending_stops[15:8]};
            leds[8+int'(floors[2:0])]=(states[2:0]!=1)||blink;
            leds[int'(floors[5:3])]=(states[5:3]!=1)||blink;
        end
        symbol=11;
        case(index)
            0:if(alarm)symbol=12;else if(states[2:0]==1)symbol=(directions[1:0]==1)?9:10;
            1:symbol={1'b0,floors[2:0]}+4'd1;
            2:if(alarm)symbol=12;else if(states[5:3]==1)symbol=(directions[3:2]==1)?9:10;
            3:symbol={1'b0,floors[5:3]}+4'd1;
        endcase
        segments=glyph(symbol);
        digit=0;
        // Two blank clock cycles at each transition eliminate segment ghosting.
        if(!rst && scan_count>1) digit[{1'b0,index}]=1;
    end
endmodule
