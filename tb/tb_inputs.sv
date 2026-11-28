`timescale 1ns/1ps
module tb_inputs;
    logic clk=0;always #5 clk=~clk;
    logic rst=1,tick=1,ghost=0,vio_alarm=0;
    logic [15:0] keys=0;logic [6:0] hall_up=0,hall_down=0;
    wire alarm;wire [15:0] car_set,car_cancel,stable_keys;
    wire [7:0] up_set,up_cancel,down_set,down_cancel;
    input_frontend #(.DEBOUNCE_TICKS(3),.LONG_TICKS(12)) dut(.*);
    logic [15:0] seen_set=0,seen_cancel=0;
    logic [7:0] seen_us=0,seen_uc=0,seen_ds=0,seen_dc=0;
    integer count_set=0,count_cancel=0;
    integer simultaneous_hall_set=0,simultaneous_hall_cancel=0;
    always @(posedge clk)if(!rst)begin
        if((car_set&car_cancel)!=0 || (up_set&up_cancel)!=0 || (down_set&down_cancel)!=0)
            $fatal(1,"short and long fired together");
        seen_set|=car_set;seen_cancel|=car_cancel;
        seen_us|=up_set;seen_uc|=up_cancel;seen_ds|=down_set;seen_dc|=down_cancel;
        if(car_set!=0)count_set++;
        if(car_cancel!=0)count_cancel++;
        if(up_set!=0 && down_set!=0)simultaneous_hall_set++;
        if(up_cancel!=0 && down_cancel!=0)simultaneous_hall_cancel++;
    end
    task automatic step(input integer n=1);repeat(n)begin @(posedge clk);#2;@(negedge clk);end endtask
    task automatic clear_seen;
        seen_set=0;seen_cancel=0;seen_us=0;seen_uc=0;seen_ds=0;seen_dc=0;count_set=0;count_cancel=0;
        simultaneous_hall_set=0;simultaneous_hall_cancel=0;
    endtask
    task automatic reset_case;
        @(negedge clk);rst=1;keys=0;hall_up=0;hall_down=0;vio_alarm=0;ghost=0;
        step(3);rst=0;step(5);clear_seen();
    endtask
    integer floor_bit;
    initial begin
        // All 16 physical keys, short registration and long cancellation.
        for(integer k=0;k<16;k++)begin
            reset_case();
            floor_bit=(k/4)*2+((k%4==0 || k%4==2)?1:0)+((k%4<2)?8:0);
            keys=16'b1<<k;step(9);
            if(seen_set!=0)$fatal(1,"short fired before release");
            keys=0;step(8);
            if(seen_set!=(16'b1<<floor_bit) || seen_cancel!=0 || count_set!=1)$fatal(1,"key mapping K%0d",k+1);
            clear_seen();keys=16'b1<<k;step(40);keys=0;step(8);
            if(seen_cancel!=(16'b1<<floor_bit) || seen_set!=0 || count_cancel!=1)$fatal(1,"key long K%0d",k+1);
        end
        // All 14 VIO levels have identical press/hold/release semantics.
        for(integer k=0;k<14;k++)begin
            reset_case();if(k<7)hall_up=7'b1<<k;else hall_down=7'b1<<(k-7);
            step(9);hall_up=0;hall_down=0;step(8);
            if(k<7 && seen_us!=(8'b1<<k))$fatal(1,"VIO up map");
            if(k>=7 && seen_ds!=(8'b1<<(k-6)))$fatal(1,"VIO down map");
            clear_seen();if(k<7)hall_up=7'b1<<k;else hall_down=7'b1<<(k-7);
            step(40);hall_up=0;hall_down=0;step(8);
            if(seen_us!=0 || seen_ds!=0)$fatal(1,"long release registered hall");
            if(k<7 && seen_uc!=(8'b1<<k))$fatal(1,"VIO up long");
            if(k>=7 && seen_dc!=(8'b1<<(k-6)))$fatal(1,"VIO down long");
        end
        reset_case();hall_up=7'h7f;hall_down=7'h7f;step(9);
        if((seen_us|seen_ds|seen_uc|seen_dc)!=0)$fatal(1,"VIO multi press fired before release");
        hall_up=0;hall_down=0;step(8);
        if(seen_us!=8'h7f || seen_ds!=8'hfe || simultaneous_hall_set!=1 || (seen_uc|seen_dc)!=0)
            $fatal(1,"14 simultaneous VIO short presses");
        clear_seen();hall_up=7'h7f;hall_down=7'h7f;step(40);hall_up=0;hall_down=0;step(8);
        if(seen_uc!=8'h7f || seen_dc!=8'hfe || simultaneous_hall_cancel!=1 || (seen_us|seen_ds)!=0)
            $fatal(1,"14 simultaneous VIO long presses");
        reset_case();hall_up=7'h14;hall_down=7'h44;step(9);hall_up=0;hall_down=0;step(8);
        if(seen_us!=8'h14 || seen_ds!=8'h88 || simultaneous_hall_set!=1)
            $fatal(1,"VIO combined up 3/5 and down 4/8");
        reset_case();hall_up=7'h04;step(7);hall_down=7'h04;step(2);hall_up=0;step(8);
        if(seen_us!=8'h04 || (seen_uc|seen_ds|seen_dc)!=0)$fatal(1,"VIO staggered short release");
        step(30);hall_down=0;step(8);
        if(seen_us!=8'h04 || seen_dc!=8'h08 || (seen_uc|seen_ds)!=0)$fatal(1,"VIO independent short/long timing");
        // Bounce shorter than debounce duration produces no gesture.
        reset_case();repeat(4)begin keys=16'h8000;step();keys=0;step();end
        step(8);if((seen_set|seen_cancel)!=0)$fatal(1,"bounce");
        // Two unrelated keys supported (no rectangle ghost).
        reset_case();keys=16'h8080;step(9);keys=0;step(8);
        if(seen_set!=16'h0044)$fatal(1,"two ordinary keys");
        // Sweep release timing across the long-press boundary: exactly one event.
        for(integer n=6;n<32;n++)begin
            reset_case();keys=16'h4000;step(n);keys=0;step(10);
            if(count_set+count_cancel!=1 || (seen_set!=0 && seen_cancel!=0))
                $fatal(1,"release/long boundary n=%0d",n);
        end
        // Alarm combinations, staggered press/release, and constituent suppression.
        reset_case();keys=16'h0008;step(7);keys=16'h000c;step(8);
        if(!alarm)$fatal(1,"physical alarm");keys=16'h0004;step(8);keys=0;step(8);
        if((seen_set|seen_cancel)!=0)$fatal(1,"alarm chord became request");
        keys=16'h0003;step(8);if(alarm)$fatal(1,"physical clear");keys=16'h0001;step(8);keys=0;step(8);
        if((seen_set|seen_cancel)!=0)$fatal(1,"clear chord became request");
        // Set wins over simultaneous clear; VIO high prevents clearing until lowered.
        keys=16'h000f;step(8);if(!alarm)$fatal(1,"set precedence");keys=0;step(8);
        vio_alarm=1;keys=16'h0003;step(8);if(!alarm)$fatal(1,"VIO alarm priority");
        vio_alarm=0;step(3);if(alarm)$fatal(1,"clear after VIO low");keys=0;step(8);
        // Input held through alarm must be discarded, not registered on release.
        clear_seen();keys=16'h8000;hall_up=7'h40;step(8);vio_alarm=1;step(3);vio_alarm=0;
        keys=16'h8003;step(8);keys=16'h8000;step(8);keys=0;hall_up=0;step(8);
        if((seen_set|seen_cancel|{8'b0,seen_us})!=0)$fatal(1,"held alarm input rearmed");
        // Ghost interruption must discard a partial ordinary gesture.
        reset_case();keys=16'h8000;step(7);ghost=1;keys=0;step(8);ghost=0;step(8);
        if((seen_set|seen_cancel)!=0)$fatal(1,"ghost produced request");
        $display("PASS tb_inputs: 16 key mappings, 14 VIO mappings, simultaneous 14-way short/long, staggered VIO timing, bounce, chords, alarm, ghost");$finish;
    end
    initial begin #1000000;$fatal(1,"inputs timeout");end
endmodule
