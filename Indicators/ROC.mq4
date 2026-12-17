#property strict
#property indicator_separate_window
#property indicator_buffers 1
#property indicator_color1 clrDodgerBlue
#property indicator_level1 0

input int PeriodROC = 10;

double ROCBuffer[];

int OnInit()
{
   if(PeriodROC < 1)
      return(INIT_PARAMETERS_INCORRECT);

   SetIndexBuffer(0, ROCBuffer);
   ArraySetAsSeries(ROCBuffer, true);

   SetIndexStyle(0, DRAW_LINE);
   SetIndexLabel(0, "ROC");
   SetIndexDrawBegin(0, PeriodROC);

   IndicatorShortName("ROC (" + IntegerToString(PeriodROC) + ")");
   IndicatorDigits(2);

   return(INIT_SUCCEEDED);
}

int OnCalculate(const int rates_total,
                const int prev_calculated,
                const datetime &time[],
                const double &open[],
                const double &high[],
                const double &low[],
                const double &close[],
                const long &tick_volume[],
                const long &volume[],
                const int &spread[])
{
   ArraySetAsSeries(close, true);

   if(prev_calculated == 0)
      ArrayInitialize(ROCBuffer, EMPTY_VALUE);

   if(rates_total <= PeriodROC)
      return(0);

   int limit = rates_total - PeriodROC - 1;

   if(prev_calculated > 0)
      limit = MathMin(limit, rates_total - prev_calculated);

   for(int i = limit; i >= 0; i--)
   {
      double previous = close[i + PeriodROC];

      ROCBuffer[i] = previous != 0.0
         ? (close[i] - previous) / previous * 100.0
         : EMPTY_VALUE;
   }

   return(rates_total);
}