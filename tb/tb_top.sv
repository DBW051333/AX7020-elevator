`timescale 1ns/1ps
module tb_top;
    logic clk=0;always #5 clk=~clk;
    logic [15:0] pressed=0;
    logic [3:0] key_col_n;
    tri [3:0] key_row_n;
    wire [15:0] matrix_led;
    wire [7:0] smg_digit,smg_segment;
    wire pl_led1_n;
    elevator_top #(.CLK_HZ(40000),.DEBOUNCE_MS(2),.LONG_MS(12),
        .TRAVEL_MS(30),.OPEN_MS(2),.HOLD_MS(3),.CLOSE_MS(2)) dut(.*);
    always_comb begin
        key_col_n=4'hf;
        for(integer r=0;r<4;r++)for(integer c=0;c<4;c++)
            if(key_row_n[r]===1'b0 && pressed[r*4+c])key_col_n[3-c]=0;
    end
    task automatic step(input integer n=1);repeat(n)begin @(posedge clk);#2;@(negedge clk);end endtask
    task automatic short_key(input logic [15:0] k);pressed=k;step(240);pressed=0;step(200);endtask
    task automatic check_pending_led(input integer led_index,input integer expected_hits);
        integer hits;
        hits=0;
        for(integer sample=0;sample<40;sample++)begin
            step();if(matrix_led[led_index])hits++;
        end
        if(hits!=expected_hits)$fatal(1,"top pending LED %0d duty got %0d expected %0d",led_index,hits,expected_hits);
    endtask
    task automatic drain;
        integer n;n=0;
        while((dut.cars|dut.ups|dut.downs)!=0 || dut.states!=0 || dut.directions!=0)begin
            step(40);n++;if(n>2000)$fatal(1,"top drain");
        end
    endtask
    logic [5:0] saved_floors,saved_states;
    initial begin
        step(66000);
        if(dut.rst || dut.floors!=0 || matrix_led!=16'h0101 || !pl_led1_n)$fatal(1,"power-up");
        // Physical K15 -> left eighth floor. Same level long press cancels it.
        short_key(16'h4000);if(!dut.cars[7])$fatal(1,"top physical request");
        check_pending_led(15,5);check_pending_led(7,0);
        pressed=16'h4000;step(1000);pressed=0;step(240);
        if(dut.cars[7])$fatal(1,"top physical cancellation");check_pending_led(15,0);drain();
        if(dut.floors[2:0]>=7)$fatal(1,"cancelled destination reached");
        // K13 -> right eighth floor and VIO independent third-floor upward hall call.
        short_key(16'h1000);dut.vio.probe_out0=7'h04;step(240);dut.vio.probe_out0=0;step(200);
        if(!dut.cars[15] || (dut.ups[7:0]|dut.ups[15:8])!=8'h04)$fatal(1,"top independent VIO/physical");
        check_pending_led(7,5);check_pending_led(15,0);
        if(dut.ups[2])begin check_pending_led(10,5);check_pending_led(2,0);end
        else begin check_pending_led(2,5);check_pending_led(10,0);end
        // Physical set, freeze, physical clear; alarm never leaks K3/K4 requests.
        pressed=16'h000c;step(240);
        if(!dut.alarm || pl_led1_n || matrix_led!=16'hffff)$fatal(1,"top alarm outputs");
        saved_floors=dut.floors;saved_states=dut.states;step(1000);
        if(dut.floors!=saved_floors || dut.states!=saved_states)$fatal(1,"top alarm freeze");
        pressed=0;step(200);pressed=16'h0003;step(240);pressed=0;step(200);
        if(dut.alarm || !pl_led1_n)$fatal(1,"top alarm clear");drain();
        if(dut.floors[5:3]!=7)$fatal(1,"right trip after alarm");
        // VIO alarm latch remains until physical clear after VIO is returned low.
        dut.vio.probe_out2=1;step(10);dut.vio.probe_out2=0;step(10);
        if(!dut.alarm)$fatal(1,"VIO alarm did not latch");
        pressed=16'h0003;step(240);pressed=0;step(200);if(dut.alarm)$fatal(1,"VIO alarm clear");
        $display("PASS tb_top: power-up, J10 scan-to-car, cancellation, VIO hall, alarm freeze/recovery, outputs");$finish;
    end
    initial begin #10000000;$fatal(1,"top timeout");end
endmodule
