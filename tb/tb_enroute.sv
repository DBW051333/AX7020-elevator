`timescale 1ns/1ps
// Independent expected stop orders for live additions; no route algorithm oracle.
module tb_enroute;
    logic clk=0;always #5 clk=~clk;
    logic rst=1,tick=1,alarm=0;
    logic [7:0] car_set=0,car_cancel=0,up_set=0,up_cancel=0,down_set=0,down_cancel=0;
    wire [2:0] floor,state;wire [1:0] direction;
    wire [7:0] car_pending,up_pending,down_pending,car_served,up_served,down_served;
    lift_car #(.TRAVEL_TICKS(3),.OPEN_TICKS(2),.HOLD_TICKS(3),.CLOSE_TICKS(2)) dut(.*);
    integer count=0,cases=0,stops[8];logic capture=0;
    always @(posedge clk) if(!rst && capture && (car_served|up_served|down_served)!=0) begin
        if(count>=8)$fatal(1,"unexpected repeated en-route stops");
        stops[count]=int'(floor);count++;
    end
    task automatic step(input integer n=1);
        repeat(n)begin @(posedge clk);#2;@(negedge clk);end
    endtask
    task automatic clear_events;
        car_set=0;car_cancel=0;up_set=0;up_cancel=0;down_set=0;down_cancel=0;
    endtask
    task automatic drain;
        integer n;
        clear_events();n=0;
        while((car_pending|up_pending|down_pending)!=0 || state!=0 || direction!=0)begin
            step();n++;if(n>600)$fatal(1,"en-route drain timeout case %0d",cases);
        end
        step(2);
    endtask
    task automatic start_trip(input integer s,d);
        capture=0;rst=1;clear_events();step(3);rst=0;step(2);
        car_set=8'b1<<s;step();clear_events();drain();
        count=0;capture=1;car_set=8'b1<<d;step();clear_events();cases++;
    endtask
    initial begin
        // All start/destination pairs, all passed landings and ahead intermediate
        // stops, both directions, for cabin / matching hall / opposing hall calls.
        for(integer s=0;s<8;s++)for(integer d=0;d<8;d++)
            for(integer p=0;p<8;p++)for(integer f=0;f<8;f++)
                if((s<=p && p<f && f<d) || (s>=p && p>f && f>d))
                    for(integer source=0;source<3;source++)begin
                        start_trip(s,d);
                        while(floor!=p || state!=1)step();
                        if(source==0)car_set=8'b1<<f;
                        else if((source==1 && d>s)||(source==2 && d<s))up_set=8'b1<<f;
                        else down_set=8'b1<<f;
                        step();clear_events();drain();capture=0;
                        if(count!=2 || stops[0]!=(source==2?d:f) || stops[1]!=(source==2?f:d))
                            $fatal(1,"live order s=%0d d=%0d at=%0d new=%0d source=%0d got=%0d,%0d",s,d,p,f,source,stops[0],stops[1]);
                    end
        // Just before landing at 5: the inbox must join the table for that decision.
        start_trip(0,7);while(floor!=3 || state!=1 || dut.timer!=2)step();
        car_set=8'h10;step();clear_events();drain();capture=0;
        if(count!=2 || stops[0]!=4 || stops[1]!=7)$fatal(1,"last-clock arrival addition");
        // A call at the exact floor-decision edge must defer departure and stop.
        start_trip(0,7);while(floor!=4 || state!=0)step();
        car_set=8'h10;step();clear_events();drain();capture=0;
        if(count!=2 || stops[0]!=4 || stops[1]!=7)$fatal(1,"decision-edge addition missed landing");
        // New floors in reverse input order still stop in physical travel order.
        start_trip(0,7);while(floor!=2 || state!=1)step();
        car_set=8'h20;step();car_set=8'h10;step();clear_events();drain();capture=0;
        if(count!=3 || stops[0]!=4 || stops[1]!=5 || stops[2]!=7)$fatal(1,"multiple live additions");
        // Cancellation removes the new intermediate stop, retaining original 8.
        start_trip(0,7);while(floor!=2 || state!=1)step();
        car_set=8'h10;step();clear_events();car_cancel=8'h10;step();clear_events();drain();capture=0;
        if(count!=1 || stops[0]!=7)$fatal(1,"cancel new intermediate request");
        // Behind the car waits for the return; a new higher endpoint extends LOOK.
        start_trip(0,7);while(floor!=2 || state!=1)step();
        car_set=8'h02;step();clear_events();drain();capture=0;
        if(count!=2 || stops[0]!=7 || stops[1]!=1)$fatal(1,"behind request reverses early");
        start_trip(0,4);while(floor!=2 || state!=1)step();
        car_set=8'h80;step();clear_events();drain();capture=0;
        if(count!=2 || stops[0]!=4 || stops[1]!=7)$fatal(1,"extended endpoint");
        $display("PASS tb_enroute cases=%0d: live cabin/hall stop order, both directions, arrival boundary, cancellation, behind/extended requests",cases);
        $finish;
    end
    initial begin #5000000;$fatal(1,"en-route global timeout");end
endmodule
