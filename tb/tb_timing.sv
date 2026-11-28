`timescale 1ns/1ps
module tb_timing;
    logic clk=0;always #5 clk=~clk;
    logic rst=1,tick=1,alarm=0;
    logic [7:0] car_set=0,car_cancel=0,up_set=0,up_cancel=0,down_set=0,down_cancel=0;
    wire [2:0] floor,state;wire [1:0] direction;
    wire [7:0] car_pending,up_pending,down_pending,car_served,up_served,down_served;
    lift_car dut(.*); // actual 2000/500/1500/500 ms parameters
    logic raw=0,inhibit=0;wire stable,short_event,long_event;
    button_bank #(.N(1)) button(.clk,.rst,.tick,.raw,.inhibit,.stable,.short_event,.long_event);
    integer short_count=0,long_count=0,n;
    always @(posedge clk)if(!rst)begin
        if(short_event)short_count++;
        if(long_event)long_count++;
    end
    task automatic step(input integer count=1);repeat(count)begin @(posedge clk);#2;@(negedge clk);end endtask
    task automatic duration(input integer s,expected);
        integer count;count=0;
        while(state==s)begin step();count++;if(count>3000)$fatal(1,"timer stuck");end
        if(count!=expected)$fatal(1,"duration state=%0d actual=%0d expected=%0d",s,count,expected);
    endtask
    initial begin
        step(3);rst=0;step(2);car_set=8'h02;step();car_set=0;
        while(state!=1)step();duration(1,2000);
        if(floor!=1)$fatal(1,"default travel target");
        step();duration(2,500);duration(3,1500);duration(4,500);step();
        raw=1;while(!stable)step();n=0;
        while(!long_event)begin step();n++;if(n>3100)$fatal(1,"default hold stuck");end
        if(n!=3000)$fatal(1,"default long threshold %0d",n);
        step(200);raw=0;step(30);
        if(short_count!=0 || long_count!=1)$fatal(1,"default long release");
        raw=1;step(2000);raw=0;step(30);
        if(short_count!=1 || long_count!=1)$fatal(1,"default short");
        $display("PASS tb_timing: exact default travel/door durations, 3000ms hold threshold, 2000ms press still registers short");$finish;
    end
    initial begin #1000000;$fatal(1,"timing timeout");end
endmodule
