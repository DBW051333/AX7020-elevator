`timescale 1ns/1ps
module tb_system;
    logic clk=0;always #5 clk=~clk;
    logic rst=1,tick=1,alarm=0;
    logic [15:0] car_set=0,car_cancel=0;
    logic [7:0] up_set=0,up_cancel=0,down_set=0,down_cancel=0;
    wire [5:0] floors,states;wire [3:0] directions;
    wire [15:0] cars,ups,downs,car_served,up_served,down_served;
    lift_system #(.TRAVEL_TICKS(3),.OPEN_TICKS(2),.HOLD_TICKS(3),.CLOSE_TICKS(2)) dut(.*);
    wire [15:0] leds;
    wire [7:0] digit,segments;
    lift_display #(.DIGIT_CYCLES(6),.BLINK_CYCLES(10),.PWM_CYCLES(1),.DIM_CYCLES(1)) display_unit(
        .clk,.rst,.alarm,.floors,.states,.directions,.pending_stops(cars|ups|downs),.leds,.digit,.segments);
    logic [15:0] expected_stops,expected_leds;
    logic [15:0] expected_car=0;
    logic [7:0] expected_up=0,expected_down=0;
    integer age_car[16],age_up[8],age_down[8];
    integer cycles=0,services=0,cases=0,alarm_cycles=0;
    integer state_hits[5],dir_hits[3];
    integer trace_count=0;
    logic capture_trace=0;
    integer trace_floor[32];
    logic [5:0] old_floors,old_states;
    logic [3:0] old_dirs;
    logic [15:0] old_cars,old_ups,old_downs;
    logic [15:0] sampled_up,sampled_down;
    // Independent request conservation scoreboard; does not mirror route decisions.
    always @(posedge clk) begin
        if(rst) begin
            expected_car=0;expected_up=0;expected_down=0;
            for(integer k=0;k<16;k++) age_car[k]=0;
            for(integer k=0;k<8;k++) begin age_up[k]=0;age_down[k]=0;end
        end else begin
            cycles++;
            old_floors=floors;old_states=states;old_dirs=directions;
            old_cars=cars;old_ups=ups;old_downs=downs;
            sampled_up=up_served;sampled_down=down_served;
            if(!alarm) begin
                expected_car=(expected_car|car_set)&~car_cancel;
                expected_up=(expected_up|up_set)&~up_cancel&8'h7f;
                expected_down=(expected_down|down_set)&~down_cancel&8'hfe;
                if((car_served&~expected_car)!=0 || ((up_served[7:0]|up_served[15:8])&~expected_up)!=0 ||
                   ((down_served[7:0]|down_served[15:8])&~expected_down)!=0) $fatal(1,"phantom service");
                for(integer c=0;c<2;c++) begin
                    if((car_served[c*8+:8]|up_served[c*8+:8]|down_served[c*8+:8])!=0) begin
                        services++;
                        if(c==0 && capture_trace)begin
                            trace_floor[trace_count]=int'(floors[2:0]);trace_count++;
                        end
                        if(states[c*3+:3]!=0) $fatal(1,"service outside floor decision");
                        if(((car_served[c*8+:8]|up_served[c*8+:8]|down_served[c*8+:8]) &
                            ~(8'b1<<floors[c*3+:3]))!=0) $fatal(1,"served wrong floor");
                    end
                end
                expected_car &= ~car_served;
                expected_up &= ~(up_served[7:0]|up_served[15:8]);
                expected_down &= ~(down_served[7:0]|down_served[15:8]);
            end else alarm_cycles++;
            #1;
            expected_stops=expected_car|ups|downs;
            expected_leds={expected_stops[7:0],expected_stops[15:8]};
            expected_leds[8+int'(floors[2:0])]=(states[2:0]!=1)||display_unit.blink;
            expected_leds[int'(floors[5:3])]=(states[5:3]!=1)||display_unit.blink;
            if(alarm)expected_leds=16'hffff;
            if(leds!==expected_leds)$fatal(1,"live pending LED mismatch cycle %0d",cycles);
            if(cars!==expected_car || (ups[7:0]|ups[15:8])!==expected_up ||
               (downs[7:0]|downs[15:8])!==expected_down) $fatal(1,"lost/extra request at cycle %0d",cycles);
            if((ups[7:0]&ups[15:8])!=0 || (downs[7:0]&downs[15:8])!=0) $fatal(1,"hall request assigned twice");
            if(alarm && {floors,states,directions,cars,ups,downs}!=={old_floors,old_states,old_dirs,old_cars,old_ups,old_downs})
                $fatal(1,"alarm did not freeze");
            for(integer c=0;c<2;c++) begin
                if(sampled_up[c*8+:8]!=0 && directions[c*2+:2]!=1) $fatal(1,"up service with wrong direction");
                if(sampled_down[c*8+:8]!=0 && directions[c*2+:2]!=2) $fatal(1,"down service with wrong direction");
                if(states[c*3+:3]>4 || directions[c*2+:2]>2) $fatal(1,"invalid FSM");
                state_hits[states[c*3+:3]]++;
                dir_hits[directions[c*2+:2]]++;
                if(floors[c*3+:3]!=old_floors[c*3+:3]) begin
                    if(old_states[c*3+:3]!=1) $fatal(1,"floor changed while stopped");
                    if(old_dirs[c*2+:2]==1 && int'(floors[c*3+:3])!=int'(old_floors[c*3+:3])+1) $fatal(1,"bad up movement");
                    if(old_dirs[c*2+:2]==2 && int'(floors[c*3+:3])!=int'(old_floors[c*3+:3])-1) $fatal(1,"bad down movement");
                end
            end
            if(!alarm && tick) begin
                for(integer k=0;k<16;k++) begin
                    age_car[k]=expected_car[k]?age_car[k]+1:0;
                    if(age_car[k]>1200) $fatal(1,"starved car %0d",k);
                end
                for(integer k=0;k<8;k++) begin
                    age_up[k]=expected_up[k]?age_up[k]+1:0;
                    age_down[k]=expected_down[k]?age_down[k]+1:0;
                    if(age_up[k]>1200 || age_down[k]>1200) $fatal(1,"starved hall %0d",k);
                end
            end
        end
    end
    task automatic step(input integer n=1);
        repeat(n) begin @(posedge clk);#2;@(negedge clk);end
    endtask
    task automatic clear_events;
        car_set=0;car_cancel=0;up_set=0;up_cancel=0;down_set=0;down_cancel=0;
    endtask
    task automatic reset_case;
        @(negedge clk);clear_events();alarm=0;tick=1;rst=1;step(3);rst=0;step(2);cases++;
    endtask
    task automatic drain;
        integer n;
        clear_events();n=0;
        while((cars|ups|downs)!=0 || states!=0 || directions!=0) begin
            step();n++;
            if(n>1200) $fatal(1,"did not drain case %0d",cases);
        end
        step(2);
    endtask
    task automatic place(input integer l,r);
        car_set=(16'b1<<l)|(16'b1<<(r+8));step();clear_events();drain();
        if(floors[2:0]!=l || floors[5:3]!=r) $fatal(1,"placement");
    endtask
    integer oracle,lc,rc,seed,nearest_floor,nearest_distance,delta,popcount;
    logic [15:0] snapshot;
    initial begin
        for(integer i=0;i<5;i++)state_hits[i]=0;
        for(integer i=0;i<3;i++)dir_hits[i]=0;
        reset_case();
        // Regression: cabin selects 5 while passing floor 3 on a trip 1 -> 8.
        reset_case();capture_trace=1;trace_count=0;
        car_set=16'h0080;step();clear_events();
        while(floors[2:0]!=2 || states[2:0]!=1)step();
        car_set=16'h0010;step();clear_events();drain();capture_trace=0;
        if(trace_count!=2 || trace_floor[0]!=4 || trace_floor[1]!=7)
            $fatal(1,"en-route 1->8 add 5 at 3: expected 5,8 got %0d,%0d",trace_floor[0]+1,trace_floor[1]+1);
        // Every pair of parked floors, each legal hall input, nearest-car dispatch.
        for(integer l=0;l<8;l++)for(integer r=0;r<8;r++)for(integer h=0;h<14;h++)begin
            reset_case();place(l,r);
            if(h<7) begin up_set=8'b1<<h;lc=(l>h)?l-h:h-l;rc=(r>h)?r-h:h-r;end
            else begin down_set=8'b1<<(h-6);lc=(l>h-6)?l-(h-6):h-6-l;rc=(r>h-6)?r-(h-6):h-6-r;end
            // Resolve tie using documented round-robin state, not a fixed car.
            oracle=(lc<rc)?0:((rc<lc)?1:int'(dut.tie));
            if(h<7 && dut.assign_up[oracle*8+h]!==1) begin #1;if(dut.assign_up[oracle*8+h]!==1)$fatal(1,"nearest up dispatch");end
            if(h>=7)begin #1;if(dut.assign_down[oracle*8+h-6]!==1)$fatal(1,"nearest down dispatch");end
            step();clear_events();drain();
        end
        $display("PASS parked-floor/hall exhaustive: 896 cases");
        // Verify the hardware nearest-floor encoder against an arithmetic oracle:
        // 8 current floors * all 255 nonempty car request subsets.
        for(integer p=0;p<8;p++)for(integer mask=1;mask<256;mask++)begin
            reset_case();place(p,0);nearest_distance=99;nearest_floor=0;popcount=0;
            for(integer f=0;f<8;f++)if((mask&(1<<f))!=0)begin
                popcount++;delta=(p>f)?p-f:f-p;
                if(delta<nearest_distance)begin nearest_distance=delta;nearest_floor=f;end
            end
            capture_trace=1;trace_count=0;car_set=16'(mask);step();clear_events();drain();capture_trace=0;
            if(trace_count!=popcount || trace_floor[0]!=nearest_floor)$fatal(1,"nearest encoder p=%0d mask=%h",p,mask);
        end
        $display("PASS nearest-floor/request-subset exhaustive: 2040 cases");
        // Every internal key; both cabins operate independently, opposite directions.
        reset_case();car_set=16'hffff;up_set=8'hff;down_set=8'hff;step();clear_events();drain();
        reset_case();place(2,6);car_set=16'h8101;up_set=8'h40;down_set=8'h08;step();clear_events();drain();
        // Exact service order for a LOOK sweep, independent of RTL decision code.
        reset_case();place(2,0);capture_trace=1;trace_count=0;
        car_set=16'h00a3;step();clear_events();drain();capture_trace=0;
        if(trace_count!=4 || trace_floor[0]!=1 || trace_floor[1]!=0 ||
            trace_floor[2]!=5 || trace_floor[3]!=7)$fatal(1,"LOOK service order");
        // Same-floor up/down must require separate service cycles.
        reset_case();place(3,7);tick=0;capture_trace=1;trace_count=0;
        up_set=8'h08;down_set=8'h08;step();clear_events();
        if(ups!=16'h0008 || downs!=16'h0008)$fatal(1,"same-floor ownership");
        tick=1;drain();capture_trace=0;
        if(trace_count!=2 || trace_floor[0]!=3 || trace_floor[1]!=3)$fatal(1,"merged opposite hall service");
        // Direction-sensitive dispatch: rising left car wins a lower-floor upward call.
        reset_case();place(0,7);car_set=16'h0180;step();clear_events();step(2);
        up_set=8'h04;#1;if(dut.assign_up!=16'h0004)$fatal(1,"directional dispatch");
        step();clear_events();drain();
        // Same-floor car/up/down coexist; cancel one source only.
        reset_case();tick=0;car_set=16'h0008;up_set=8'h08;down_set=8'h08;step();clear_events();
        up_cancel=8'h08;step();clear_events();
        if(cars!=16'h0008 || (downs[7:0]|downs[15:8])!=8'h08 || ups!=0)$fatal(1,"source cancellation isolation");
        car_cancel=16'h0008;step();clear_events();tick=1;drain();
        // Cancel before dispatch, while moving, at arrival decision, during each door phase.
        for(integer s=0;s<5;s++)begin
            reset_case();car_set=16'h0080;step();clear_events();
            while(states[2:0]!=s)step();
            car_cancel=16'h0080;step();clear_events();drain();
        end
        reset_case();car_set=16'h0080;step();clear_events();
        while(states[2:0]!=1)step();
        step();car_cancel=16'h0080;step();clear_events();drain();
        if(floors[2:0]!=1)$fatal(1,"cancel moving must finish only one segment");
        // Simultaneous add/cancel: cancellation wins; duplicate presses are idempotent.
        reset_case();tick=0;car_set=16'h0040;car_cancel=16'h0040;up_set=8'h04;up_cancel=8'h04;
        step();clear_events();if((cars|ups)!=0)$fatal(1,"cancel precedence");
        car_set=16'h0040;step(5);clear_events();tick=1;drain();
        // Reset and alarm at every engine phase; no progress or input acceptance in alarm.
        for(integer s=0;s<5;s++)begin
            reset_case();car_set=16'h0080;step();clear_events();
            while(states[2:0]!=s)step();alarm=1;
            car_set=16'hffff;car_cancel=16'hffff;up_set=8'h7f;down_set=8'hfe;step(12);
            clear_events();alarm=0;drain();
        end
        // Reset from every phase cancels all tasks and returns both cars to floor 1.
        for(integer s=0;s<5;s++)begin
            reset_case();car_set=16'h0080;step();clear_events();
            while(states[2:0]!=s)step();rst=1;step(3);rst=0;step(2);
            if(floors!=0 || states!=0 || (cars|ups|downs)!=0)$fatal(1,"reset in phase %0d",s);
            car_set=16'h0002;step();clear_events();drain();
        end
        // Continuing new calls must not starve a preexisting opposite-direction request.
        reset_case();car_set=16'h0080;down_set=8'h02;step();clear_events();
        for(integer n=0;n<2000;n++)begin
            car_set=16'h0081;up_set=8'h7f;step();clear_events();
        end
        drain();
        // Reproducible random events, cancellations, reset/alarm, and skipped tick enables.
        for(integer run=0;run<4;run++)begin
            reset_case();seed=32'h1234567+run;
            for(integer n=0;n<12000;n++)begin
                seed=seed^(seed<<13);seed=seed^(seed>>17);seed=seed^(seed<<5);
                clear_events();tick=(n%5!=0);alarm=(n%499<9);
                if(n%3==0)car_set=16'b1<<(seed&15);
                if(n%7==0)car_cancel=16'b1<<((seed>>4)&15);
                if(n%5==0)up_set=8'b1<<((seed>>8)&7);
                if(n%11==0)down_set=8'b1<<((seed>>11)&7);
                if(n%13==0)up_cancel=8'b1<<((seed>>14)&7);
                if(n%17==0)down_cancel=8'b1<<((seed>>17)&7);
                step();
            end
            clear_events();alarm=0;tick=1;drain();
        end
        for(integer i=0;i<5;i++)if(state_hits[i]==0)$fatal(1,"uncovered state %0d",i);
        for(integer i=0;i<3;i++)if(dir_hits[i]==0)$fatal(1,"uncovered direction %0d",i);
        $display("PASS tb_system cases=%0d cycles=%0d services=%0d alarm_cycles=%0d",cases,cycles,services,alarm_cycles);
        $finish;
    end
    initial begin #20000000;$fatal(1,"global timeout");end
endmodule
