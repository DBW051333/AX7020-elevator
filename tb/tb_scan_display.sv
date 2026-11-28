`timescale 1ns/1ps
module tb_scan_display;
    logic clk=0;always #5 clk=~clk;
    logic rst=1;
    logic [15:0] pressed=0;
    logic [3:0] cols_n;
    wire [1:0] row_index;wire [15:0] keys;wire ghost;
    keypad_scan #(.SLOT_CYCLES(8)) scanner(.*);
    // Electrical connectivity model of a matrix without isolation diodes.
    // Three corners propagate a driven low through connected rows/columns.
    logic [3:0] reached_rows,reached_cols;
    always_comb begin
        reached_rows=4'b1<<row_index;reached_cols=0;
        for(integer n=0;n<8;n++)begin
            for(integer r=0;r<4;r++)for(integer c=0;c<4;c++)begin
                if(pressed[r*4+c] && reached_rows[r])reached_cols[c]=1;
                if(pressed[r*4+c] && reached_cols[c])reached_rows[r]=1;
            end
        end
        for(integer c=0;c<4;c++)cols_n[3-c]=~reached_cols[c];
    end
    logic alarm=0;
    logic [5:0] floors={3'd5,3'd2},states={3'd1,3'd0};
    logic [3:0] directions={2'd2,2'd0};
    logic [15:0] pending_stops=0;
    wire [15:0] leds;wire [7:0] digit,segments;
    lift_display #(.DIGIT_CYCLES(6),.BLINK_CYCLES(10),.PWM_CYCLES(16),.DIM_CYCLES(2)) display_unit(.*);
    task automatic step(input integer n=1);repeat(n)begin @(posedge clk);#2;@(negedge clk);end endtask
    integer blink_on=0,blink_off=0,active_digits=0;
    integer dim_hits[16];
    initial begin
        step(3);rst=0;step(40);
        for(integer k=0;k<16;k++)begin
            pressed=16'b1<<k;step(80);
            if(keys!=pressed || ghost)$fatal(1,"scan K%0d",k+1);
            pressed=0;step(80);if(keys!=0)$fatal(1,"scan release");
        end
        // Same-row alarm pair and unrelated diagonal pair are valid.
        pressed=16'h000c;step(80);if(keys!=pressed || ghost)$fatal(1,"alarm pair scan");
        pressed=0;step(80);pressed=16'h8001;step(80);if(keys!=pressed || ghost)$fatal(1,"diagonal scan");
        // Three-corner ghost is latched until all keys are released.
        pressed=16'h0013;step(80);if(!ghost || keys!=0)$fatal(1,"ghost not rejected");
        pressed=16'h0010;step(80);if(!ghost || keys!=0)$fatal(1,"ghost prematurely rearmed");
        pressed=0;step(80);if(ghost || keys!=0)$fatal(1,"ghost did not clear");
        pressed=16'h0010;step(80);if(keys!=pressed)$fatal(1,"scan did not recover");
        for(integer n=0;n<100;n++)begin
            step();
            if((leds&~16'h0420)!=0 || !leds[10])$fatal(1,"position LEDs");
            if(leds[5])blink_on++;else blink_off++;
            if((digit & (digit-1'b1))!=0 || digit[7:4]!=0)$fatal(1,"display multiplex");
            case(digit)
                1:if(segments!=8'hbf)$fatal(1,"stop glyph");
                2:if(segments!=8'hb0)$fatal(1,"left floor glyph");
                4:if(segments!=8'ha1)$fatal(1,"down glyph");
                8:if(segments!=8'h82)$fatal(1,"right floor glyph");
                0:;
                default:$fatal(1,"digit selection");
            endcase
            if(digit!=0)active_digits|=int'(digit);
        end
        if(blink_on==0 || blink_off==0 || active_digits!=15)$fatal(1,"uncovered display blink/digits");
        states={3'd0,3'd1};directions={2'd0,2'd1};floors={3'd7,3'd0};step(30);
        if(!leds[7])$fatal(1,"right top floor LED");
        alarm=1;step(30);if(leds!=16'hffff)$fatal(1,"alarm LED override");
        while(digit!=1)step();if(segments!=8'h86)$fatal(1,"alarm E glyph");
        alarm=0;states=0;step(30);if(leds!=16'h0180)$fatal(1,"steady LEDs after alarm");
        for(integer k=0;k<16;k++)begin
            pending_stops=16'b1<<k;
            for(integer led_index=0;led_index<16;led_index++)dim_hits[led_index]=0;
            for(integer sample=0;sample<16;sample++)begin
                step();
                for(integer led_index=0;led_index<16;led_index++)
                    if(leds[led_index])dim_hits[led_index]++;
            end
            for(integer led_index=0;led_index<16;led_index++)begin
                if(led_index==8 || led_index==7)begin
                    if(dim_hits[led_index]!=16)$fatal(1,"current floor lost priority");
                end else if(led_index==((k<8)?k+8:k-8))begin
                    if(dim_hits[led_index]!=2)$fatal(1,"pending floor mapping/duty bit %0d",k);
                end else if(dim_hits[led_index]!=0)$fatal(1,"unexpected pending LED");
            end
        end
        pending_stops=16'hffff;
        while(display_unit.pwm_count!=0)step();
        #1;if(leds!=16'hffff)$fatal(1,"pending additions delayed");
        pending_stops=0;#1;if(leds!=16'h0180)$fatal(1,"pending cancellation delayed");
        pending_stops=16'hffff;states={3'd1,3'd1};
        while(display_unit.blink || display_unit.pwm_count>=2)step();
        #1;if(leds!=16'hfe7f)$fatal(1,"pending overrode current floor blink-off");
        alarm=1;#1;if(leds!=16'hffff)$fatal(1,"alarm over dim/blink");
        alarm=0;pending_stops=0;states=0;
        rst=1;step(2);rst=0;step();
        if(leds!=16'h0180)$fatal(1,"reset left stale dim LEDs");
        $display("PASS tb_scan_display: all keys, electrical ghost, multi-key, LED blink/alarm, four digit glyphs, 16 pending LEDs at 1/8 duty, live changes and priority");$finish;
    end
    initial begin #1000000;$fatal(1,"scan/display timeout");end
endmodule
