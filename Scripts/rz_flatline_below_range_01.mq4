//+------------------------------------------------------------------+
//|                                   rz_flatline_below_range_01.mq4 |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+
#property copyright "Copyright 2026, MetaQuotes Ltd."
#property link      "https://www.mql5.com"
#property version   "1.00"
#property strict
#property script_show_inputs
//--- input parameters
input datetime      start;
input datetime      finish;
//+------------------------------------------------------------------+
//| Script program start function                                    |
//+------------------------------------------------------------------+
void OnStart()
{
    datetime dt1;
    datetime dt2;
    
    if(FindTwoVLines(dt1, dt2))
    {
        PutFlatLineBelowBarRange(dt1, dt2);
    }
    else
    {
        Print("No two vertical lines found. Aborting...");
    }
}
//+------------------------------------------------------------------+
datetime FindVLine(int& i)
{
    while(i < ObjectsTotal())
    {
        if(OBJ_VLINE == ObjectType(ObjectName(0, i)))
        {
            return (datetime)ObjectGetInteger(0, ObjectName(0, i), OBJPROP_TIME);
        }
        
        i++;
    }
    
    return D'1970.01.01';
}

bool FindTwoVLines(datetime& dt1, datetime& dt2)
{
    int i = 0;
    
    dt1 = FindVLine(i);

    if(dt1 == D'1970.01.01') return false;
    
    i++;
    
    dt2 = FindVLine(i);
    
    if(dt2 == D'1970.01.01') return false;
    
    return true;
}

double GetBarRangeLowestLow(datetime dt1, datetime dt2)
{
    int s1 = iBarShift(_Symbol, _Period, dt1);
    int s2 = iBarShift(_Symbol, _Period, dt2);
    
    int c = s1 - s2 + 1;
    
    int lli = iLowest(_Symbol, _Period, MODE_LOW, c, s2);
    
    double llv = Low[lli];

/*    
    Print(
        "DEBUG: GetBarRangeLowestLow: ", 
        "dt1=", TimeToString(dt1),
        ", dt2=", TimeToString(dt2),
        ", s1=", s1,
        ", s2=", s2,
        ", c=", c,
        ", lli=", lli,
        ", llv=", DoubleToString(llv)
        );
*/    
    return llv;
}

bool ObjectExists(string objectName)
{
    return ObjectFind(0, objectName) >= 0;
}

void PutFlatLineBelowBarRange(datetime dt1, datetime dt2)
{
    
    string objectName = "rz_flatline_below_range_01";
    
    if(ObjectExists(objectName))
    {
        ObjectDelete(0, objectName);
    }
    
    double ll = GetBarRangeLowestLow(dt1, dt2);
    
    bool created = ObjectCreate(
        0, objectName, OBJ_TREND, 0, dt1, ll, dt2, ll
    );
    
    if(created)
    {
        ObjectSetInteger(0, objectName, OBJPROP_RAY, 0);
    }
}
